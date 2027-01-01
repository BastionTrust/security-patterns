#!/bin/bash
# =====================================================================
# BastionTrust AI Pattern A1 - Azure OpenAI, public or private - one-command rebuild
# Published copy: the lab-only attack tooling (receiver app, simulated poisoned package,
# insider test routes) is removed. App code is deployed from ../app.
# FINAL private/locked-down state in West US 3 with AZURE FIREWALL STANDARD
#
# MODEL RESOURCE (match Microsoft's latest direction):
#   default            -> MICROSOFT FOUNDRY resource  bt-a1-foundry-<sfx>
#                         (kind AIServices, --allow-project-management true, project proj-a1)
#   MODEL_KIND=classic -> classic Azure OpenAI resource bt-a1-aoai-<sfx> (kind OpenAI)
#   e.g.  MODEL_KIND=classic bash rebuild.sh     (or: bash rebuild.sh --classic)
#   Both get the same locks: disableLocalAuth, publicNetworkAccess Disabled,
#   networkAcls.bypass=None (trusted-services exception OFF), PE groupId 'account'
#   with all 3 privatelink DNS zones, app MI = Cognitive Services OpenAI User.
#
# FIREWALL: AZURE FIREWALL STANDARD
# + DNS PROXY (for the DNS-gap fix / AZFWDnsQuery visibility + FQDN filtering).
#
# Usage:  SFX=<suffix> bash rebuild.sh     (SFX defaults to demo01; use your own unique suffix)
# Prereqs: az CLI logged in, subscription = BastionTrust-Lab, app code in ../app (the app folder of this package).
#
# WHY STANDARD (verified Microsoft Learn /azure/firewall/change-sku, Dec 2026):
#   "Upgrading from Basic to Standard isn't supported." Basic SKU can't change SKU
#   in place, so deploy STANDARD directly. Standard adds DNS proxy + FQDN
#   filtering in network rules + threat-intel; it does NOT add TLS inspection/IDPS
#   (that is Premium). Expect ~25-40 min wall time (firewall ~7-15 min).
#
# QUIRKS handled: East US/East US2 = 0 B1 quota (use westus3); AOAI endpoint can lag
#   provisioningState (poll endpoint + retry deployment); private resources need -l;
#   Standard firewall needs only a DATA ip-config (no mgmt IP, unlike Basic).
#   DNS proxy: private DNS zones MUST be linked to the HUB vnet too (firewall resolves
#   from hub context) or privatelink FQDNs won't return the private IP.
# =====================================================================
set -u
RG=${RG:-rg-bt-a1-private-ai}
LOC=${LOC:-westus3}
SFX=${SFX:-demo01}
MODEL_KIND=${MODEL_KIND:-foundry}
for a in "$@"; do case "$a" in --classic) MODEL_KIND=classic;; --foundry) MODEL_KIND=foundry;; esac; done
case "$MODEL_KIND" in
  foundry) AI=bt-a1-foundry-$SFX; PE=pe-foundry; ZG=zg-foundry; CONN=foundry-conn; DIAG=diag-foundry ;;
  classic) AI=bt-a1-aoai-$SFX;    PE=pe-aoai;    ZG=zg-aoai;    CONN=aoai-conn;    DIAG=diag-aoai ;;
  *) echo "MODEL_KIND must be foundry or classic"; exit 2 ;;
esac
PROJECT=proj-a1
APP=app-bt-a1-$SFX
LAW=law-bt-a1-$SFX
HERE=$(cd "$(dirname "$0")" && pwd)
say(){ echo "[$(date '+%H:%M:%S')] $*"; }

say "0. Resource group + providers (SFX=$SFX)"
az group create -n $RG -l $LOC -o none
for p in Microsoft.CognitiveServices Microsoft.Network Microsoft.Web Microsoft.OperationalInsights Microsoft.Security; do
  az provider register -n $p -o none 2>/dev/null
done

say "1. Log Analytics + networking + private DNS zones (linked to spoke AND hub)"
az monitor log-analytics workspace create -g $RG -n $LAW -l $LOC --retention-time 30 -o none
az network vnet create -g $RG -n vnet-hub -l $LOC --address-prefixes 10.0.0.0/16 --subnet-name AzureFirewallSubnet --subnet-prefixes 10.0.1.0/26 -o none
az network vnet subnet create -g $RG --vnet-name vnet-hub -n AzureFirewallManagementSubnet --address-prefixes 10.0.2.0/26 -o none
az network vnet create -g $RG -n vnet-spoke -l $LOC --address-prefixes 10.1.0.0/16 --subnet-name snet-app-integration --subnet-prefixes 10.1.1.0/24 -o none
az network vnet subnet create -g $RG --vnet-name vnet-spoke -n snet-private-endpoints --address-prefixes 10.1.2.0/24 -o none
az network vnet peering create -g $RG -n hub-to-spoke --vnet-name vnet-hub --remote-vnet vnet-spoke --allow-vnet-access -o none
az network vnet peering create -g $RG -n spoke-to-hub --vnet-name vnet-spoke --remote-vnet vnet-hub --allow-vnet-access -o none
for z in privatelink.openai.azure.com privatelink.cognitiveservices.azure.com privatelink.services.ai.azure.com; do
  az network private-dns zone create -g $RG -n $z -o none
  az network private-dns link vnet create -g $RG -z $z -n link-spoke --virtual-network vnet-spoke --registration-enabled false -o none
  az network private-dns link vnet create -g $RG -z $z -n link-hub --virtual-network vnet-hub --registration-enabled false -o none
done

say "2. Model resource ($MODEL_KIND: $AI) + gpt-4.1-mini (poll for endpoint, retry deployment)"
if [ "$MODEL_KIND" = "foundry" ]; then
  # Microsoft Foundry resource (Learn: /azure/foundry/tutorials/quickstart-create-foundry-resources)
  az cognitiveservices account create -g $RG -n $AI -l $LOC --kind AIServices --sku S0 --custom-domain $AI \
    --assign-identity --allow-project-management true --yes -o none
else
  # Classic Azure OpenAI resource (kept for the "classic vs Foundry" comparison segment)
  az cognitiveservices account create -g $RG -n $AI -l $LOC --kind OpenAI --sku S0 --custom-domain $AI --yes -o none
fi
for i in $(seq 1 40); do
  ep=$(az cognitiveservices account show -g $RG -n $AI --query properties.endpoint -o tsv 2>/dev/null)
  st=$(az cognitiveservices account show -g $RG -n $AI --query properties.provisioningState -o tsv 2>/dev/null)
  [ "$st" = "Succeeded" ] && [ -n "$ep" ] && break; sleep 15
done
for i in $(seq 1 20); do
  az cognitiveservices account deployment create -g $RG -n $AI --deployment-name gpt-41-mini \
    --model-name gpt-4.1-mini --model-version 2025-04-14 --model-format OpenAI \
    --sku-name GlobalStandard --sku-capacity 50 -o none 2>/dev/null && break; sleep 20
done
if [ "$MODEL_KIND" = "foundry" ]; then
  az cognitiveservices account project create -g $RG -n $AI --project-name $PROJECT -l $LOC -o none
  say "   project $PROJECT: $(az cognitiveservices account project show -g $RG -n $AI --project-name $PROJECT --query properties.provisioningState -o tsv)"
fi

say "3. App Service plan (B1 Linux) + app"
az appservice plan create -g $RG -n plan-bt-a1 -l $LOC --sku B1 --is-linux -o none
az webapp create -g $RG -p plan-bt-a1 -n $APP --runtime "PYTHON:3.12" -o none
az webapp config set -g $RG -n $APP --startup-file "gunicorn --bind=0.0.0.0:8000 --timeout 120 app:app" -o none
EP="https://$AI.openai.azure.com"
# Production app settings (no secrets; keyless via managed identity)
az webapp config appsettings set -g $RG -n $APP --settings \
  AZURE_OPENAI_ENDPOINT="$EP" AZURE_OPENAI_DEPLOYMENT="gpt-41-mini" AZURE_OPENAI_API_VERSION="2024-10-21" \
  AUTH_MODE="entra" AOAI_SCOPE="https://ai.azure.com/.default" \
  SCM_DO_BUILD_DURING_DEPLOYMENT="true" -o none
APPFILES="app.py requirements.txt startup.sh"
( cd "$HERE/../app" && APPFILES="$APPFILES" python3 -c "import zipfile,os;z=zipfile.ZipFile('/tmp/app.zip','w',zipfile.ZIP_DEFLATED);[z.write(f) for f in os.environ['APPFILES'].split()];z.close()" )
az webapp deploy -g $RG -n $APP --src-path /tmp/app.zip --type zip -o none

say "4. Managed identity + inference role"
PID=$(az webapp identity assign -g $RG -n $APP --query principalId -o tsv)
AIID=$(az cognitiveservices account show -g $RG -n $AI --query id -o tsv)
az role assignment create --assignee-object-id $PID --assignee-principal-type ServicePrincipal \
  --role "Cognitive Services OpenAI User" --scope $AIID -o none

say "5. Private endpoint $PE (+3 DNS zone groups), disable keys, disable public access, trusted-services exception OFF"
az network private-endpoint create -g $RG -n $PE -l $LOC --vnet-name vnet-spoke --subnet snet-private-endpoints \
  --private-connection-resource-id $AIID --group-id account --connection-name $CONN -o none
az network private-endpoint dns-zone-group create -g $RG --endpoint-name $PE -n $ZG --private-dns-zone privatelink.openai.azure.com --zone-name openai -o none
az network private-endpoint dns-zone-group add -g $RG --endpoint-name $PE -n $ZG --private-dns-zone privatelink.cognitiveservices.azure.com --zone-name cognitiveservices -o none
az network private-endpoint dns-zone-group add -g $RG --endpoint-name $PE -n $ZG --private-dns-zone privatelink.services.ai.azure.com --zone-name servicesai -o none
az rest --method patch --url "$AIID?api-version=2025-06-01" --body '{"properties":{"disableLocalAuth":true}}' -o none
az rest --method patch --url "$AIID?api-version=2025-06-01" --body '{"properties":{"publicNetworkAccess":"Disabled"}}' -o none
# bypass=None clears "Allow Azure services on the trusted services list" (portal default shows it CHECKED
# while the API reports networkAcls=null). Learn: revoke the exception with networkAcls.bypass = None.
az rest --method patch --url "$AIID?api-version=2025-06-01" --body '{"properties":{"networkAcls":{"bypass":"None","defaultAction":"Deny"}}}' -o none

say "6. VNet integration + allTraffic routing"
az network vnet subnet update -g $RG --vnet-name vnet-spoke -n snet-app-integration --delegations Microsoft.Web/serverFarms -o none
az webapp vnet-integration add -g $RG -n $APP --vnet vnet-spoke --subnet snet-app-integration -o none
APPID=$(az webapp show -g $RG -n $APP --query id -o tsv)
az resource update --ids $APPID --set properties.outboundVnetRouting.allTraffic=true -o none

say "7. Azure Firewall STANDARD + DNS proxy (deployed LAST; ~7-15 min)"
az network public-ip create -g $RG -n pip-fw-data -l $LOC --sku Standard --allocation-method Static -o none
az network firewall policy create -g $RG -n fwpol-bt-a1 -l $LOC --sku Standard -o none
az network firewall create -g $RG -n fw-bt-a1 -l $LOC --sku AZFW_VNet --tier Standard \
  --vnet-name vnet-hub --conf-name fw-ipconfig --public-ip pip-fw-data --firewall-policy fwpol-bt-a1 -o none
FWIP=$(az network firewall show -g $RG -n fw-bt-a1 --query "ipConfigurations[0].privateIPAddress" -o tsv)
# DNS proxy ON so every app DNS query is logged (AZFWDnsQuery) and FQDN network rules work
az network firewall policy update -g $RG -n fwpol-bt-a1 --enable-dns-proxy true -o none
# route all app egress through the firewall
az network route-table create -g $RG -n rt-app-egress -l $LOC -o none
az network route-table route create -g $RG --route-table-name rt-app-egress -n to-fw --address-prefix 0.0.0.0/0 --next-hop-type VirtualAppliance --next-hop-ip-address $FWIP -o none
az network vnet subnet update -g $RG --vnet-name vnet-spoke -n snet-app-integration --route-table rt-app-egress -o none
# point spoke VNet + app DNS at the firewall proxy
az network vnet update -g $RG -n vnet-spoke --dns-servers $FWIP -o none
az webapp config appsettings set -g $RG -n $APP --settings WEBSITE_DNS_SERVER="$FWIP" WEBSITE_VNET_ROUTE_ALL="1" -o none
# application rule: allow only Entra sign-in FQDNs (keyless token acquisition)
az network firewall policy rule-collection-group create -g $RG --policy-name fwpol-bt-a1 -n rcg-app --priority 200 -o none
az network firewall policy rule-collection-group collection add-filter-collection -g $RG --policy-name fwpol-bt-a1 \
  --rule-collection-group-name rcg-app -n allow-entra --collection-priority 200 --action Allow \
  --rule-name entra-login --rule-type ApplicationRule --protocols Https=443 --source-addresses "10.1.1.0/24" \
  --target-fqdns login.microsoftonline.com login.microsoft.com login.windows.net "*.login.microsoftonline.com" "*.login.microsoft.com" -o none
# network rule: FQDN-filtered egress (Standard resolves FQDNs via DNS proxy). Allow only Entra; everything else default-deny.
az network firewall policy rule-collection-group collection add-filter-collection -g $RG --policy-name fwpol-bt-a1 \
  --rule-collection-group-name rcg-app -n allow-entra-net --collection-priority 210 --action Allow \
  --rule-name entra-net --rule-type NetworkRule --ip-protocols TCP --source-addresses "10.1.1.0/24" \
  --destination-fqdns login.microsoftonline.com login.microsoft.com login.windows.net --destination-ports 443 -o none
az webapp restart -g $RG -n $APP -o none

say "7b. Azure DNS security policy (BLOCK DNS-tunnel exfil; logs via DnsResponse)"
HUBID=$(az network vnet show -g $RG -n vnet-hub --query id -o tsv)
az dns-resolver domain-list create -g $RG -n dl-exfil-block -l $LOC --domains '["example.com.","exfil.example.com."]' -o none
DLID=$(az dns-resolver domain-list show -g $RG -n dl-exfil-block --query id -o tsv)
az dns-resolver policy create -g $RG -n dnspol-bt-a1 -l $LOC -o none
az dns-resolver policy dns-security-rule create -g $RG --policy-name dnspol-bt-a1 -n block-exfil -l $LOC \
  --priority 100 --action '{action-type:Block}' --domain-lists "[{id:$DLID}]" --rule-state Enabled -o none
az dns-resolver policy vnet-link create -g $RG --policy-name dnspol-bt-a1 -n link-hub --virtual-network "{id:$HUBID}" -l $LOC -o none

say "8. Diagnostics + audit policies"
LAWID=$(az monitor log-analytics workspace show -g $RG -n $LAW --query id -o tsv)
FWID=$(az network firewall show -g $RG -n fw-bt-a1 --query id -o tsv)
az monitor diagnostic-settings create --name $DIAG --resource $AIID --workspace $LAWID \
  --logs '[{"category":"Audit","enabled":true},{"category":"RequestResponse","enabled":true}]' \
  --metrics '[{"category":"AllMetrics","enabled":true}]' -o none
az monitor diagnostic-settings create --name diag-fw --resource $FWID --workspace $LAWID --export-to-resource-specific true \
  --logs '[{"category":"AZFWApplicationRule","enabled":true},{"category":"AZFWNetworkRule","enabled":true},{"category":"AZFWDnsQuery","enabled":true}]' -o none
DNSPOLID=$(az dns-resolver policy show -g $RG -n dnspol-bt-a1 --query id -o tsv)
az monitor diagnostic-settings create --name diag-dnspol --resource "$DNSPOLID" --workspace $LAWID --logs '[{"category":"DnsResponse","enabled":true}]' -o none
RGID=$(az group show -n $RG --query id -o tsv)
az policy assignment create --name a1-key-disabled --scope $RGID --policy 71ef260a-8f18-47b7-abcb-62d0673d94dc --params '{"effect":{"value":"Audit"}}' -o none
az policy assignment create --name a1-net-restrict --scope $RGID --policy 037eea7a-bd0a-46c5-9a66-03aea78705d3 --params '{"effect":{"value":"Audit"}}' -o none
az policy assignment create --name a1-private-link --scope $RGID --policy d6759c02-b87f-42b7-892e-71b3f471d782 -o none

say "DONE (SFX=$SFX, MODEL_KIND=$MODEL_KIND, model resource=$AI). App: https://$(az webapp show -g $RG -n $APP --query defaultHostName -o tsv)"
