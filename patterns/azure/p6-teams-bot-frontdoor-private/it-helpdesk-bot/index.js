// BastionTrust Pattern P6 — IT Helpdesk Bot
// Real Bot Framework SDK bot. Inbound POST /api/messages is authenticated by
// CloudAdapter + ConfigurationBotFrameworkAuthentication using a user-assigned
// managed identity (no client secret).
//
// Required app settings (set on the Web App, never hard-code IDs in source):
//   MicrosoftAppType=UserAssignedMSI
//   MicrosoftAppId=<user-assigned managed identity client id>
//   MicrosoftAppTenantId=<tenant id>
//
// The SDK rejects MicrosoftAppPassword when MicrosoftAppType is UserAssignedMSI.

'use strict';

const express = require('express');
const {
  CloudAdapter,
  ConfigurationBotFrameworkAuthentication,
  ActivityHandler,
  MessageFactory,
} = require('botbuilder');

const botFrameworkAuthentication = new ConfigurationBotFrameworkAuthentication(process.env);
const adapter = new CloudAdapter(botFrameworkAuthentication);

adapter.onTurnError = async (context, error) => {
  console.error('[onTurnError]', error && error.stack ? error.stack : error);
  try {
    await context.sendActivity('The IT Helpdesk Bot hit an error while processing that message. Please try again.');
  } catch (sendError) {
    console.error('[onTurnError] failed to send error activity', sendError);
  }
};

// Lab ticket catalog. A production helpdesk bot would look these up in the
// internal ticketing system over the private network.
const TICKETS = {
  '4821': {
    title: 'VPN certificate renewal for Finance team',
    status: 'In Progress (Tier-2 Network Ops)',
    lastUpdate: 'Certificate issued from internal PKI; deploying to gateway at 4:00 PM ET',
  },
  '3107': {
    title: 'Laptop replacement for a new starter',
    status: 'Waiting on hardware (Desktop Support)',
    lastUpdate: 'Device imaged and staged; pickup scheduled for the next business morning',
  },
  '5590': {
    title: 'Shared mailbox access request',
    status: 'Pending approval (Identity Operations)',
    lastUpdate: 'Manager approval received; access grant queued',
  },
};

const SECURITY_NOTE =
  'Security note: Served from a 100% private Azure App Service via Front Door Premium WAF + Private Link, authenticated with User-Assigned Managed Identity.';

const HELP_TEXT =
  "Hi! I'm the BastionTrust IT Helpdesk Bot. Try asking: Check status of ticket 4821";

function extractTicketNumber(text) {
  const match = String(text || '').match(/\b(\d{3,6})\b/);
  return match ? match[1] : null;
}

function formatTicket(number) {
  const ticket = TICKETS[number];
  if (!ticket) {
    return [
      'Ticket #' + number,
      'Status: Not found in the lab ticket catalog',
      'Last Update: No matching ticket. Try ticket 4821.',
      SECURITY_NOTE,
    ].join('\n\n');
  }
  return [
    'Ticket #' + number + ': ' + ticket.title,
    'Status: ' + ticket.status,
    'Last Update: ' + ticket.lastUpdate,
    SECURITY_NOTE,
  ].join('\n\n');
}

function replyFor(text) {
  const raw = String(text || '').trim();
  const lower = raw.toLowerCase();
  const ticket = extractTicketNumber(raw);
  if (ticket) return formatTicket(ticket);
  if (!raw || lower === 'help' || /^(hi|hello|hey|start)\b/.test(lower)) return HELP_TEXT;
  return HELP_TEXT + '\n\nI can look up a ticket when your message includes a ticket number.';
}

class ItHelpdeskBot extends ActivityHandler {
  constructor() {
    super();
    this.onMessage(async (context, next) => {
      const text = context.activity.text || '';
      console.log('[message] received text length', text.length);
      await context.sendActivity(MessageFactory.text(replyFor(text)));
      await next();
    });
    this.onMembersAdded(async (context, next) => {
      for (const member of context.activity.membersAdded || []) {
        if (member.id !== context.activity.recipient.id) {
          await context.sendActivity(MessageFactory.text(HELP_TEXT));
        }
      }
      await next();
    });
  }
}

const bot = new ItHelpdeskBot();
const app = express();
app.use(express.json({ limit: '1mb' }));

// Internal health only. Front Door's custom WAF path rule blocks non-/api/messages
// paths from the internet, so this endpoint is not a public probe target.
app.get(['/', '/health'], (_req, res) => {
  res.status(200).json({
    status: 'ok',
    app: 'BastionTrust P6 IT Helpdesk Bot',
  });
});

app.post('/api/messages', async (req, res) => {
  await adapter.process(req, res, (context) => bot.run(context));
});

const port = process.env.PORT || 3978;
app.listen(port, '0.0.0.0', () => {
  console.log('IT Helpdesk Bot listening on ' + port);
  console.log('MicrosoftAppType=', process.env.MicrosoftAppType || '(unset)');
  console.log('MicrosoftAppId set=', Boolean(process.env.MicrosoftAppId));
  console.log('MicrosoftAppTenantId set=', Boolean(process.env.MicrosoftAppTenantId));
});
