# MBWAY.PRO — OpenBot Operating Team & Customer Services

Status: operating model baseline — 9 December 2026

## 1. Operating model

MBWAY.PRO is operated by a dedicated OpenBot team. The team works across WebChat, Telegram and WhatsApp through a shared conversation, customer and task layer. Channels are adapters, not separate customer records or separate operating systems.

The backend remains the system of record for merchant status, payments, reservations, service orders, approvals and audit history. OpenBot agents use narrowly scoped backend tools. Agents must never use database credentials directly or bypass business APIs.

## 2. Initial agent team

### A. Operations Orchestrator
- Receives events from all enabled channels.
- Identifies the merchant and conversation.
- Classifies intent: onboarding, payment/reservation, support, account operations, digital services or sales.
- Creates and assigns tasks; tracks SLA and escalations.
- Routes sensitive or ambiguous cases to a human.
- Does not approve payments, activate merchants, alter routing or change financial records.

### B. Onboarding & Customer Success Agent
- Guides registration, profile completion, tier selection and reservation.
- Explains PIX, Crypto and IBAN payment procedures.
- Tracks required information and missing documents.
- For manual Crypto/IBAN payments, collects proof and creates a review case.
- Communicates the estimated onboarding time as up to/around 30 minutes only after the team confirms receipt of funds; never starts the clock from proof upload.
- After backend-confirmed PIX payment, guides the merchant through remaining onboarding and review.
- Cannot mark a reservation paid or activate an account.

### C. Payments Operations Agent
- Monitors payment and reservation events, webhook exceptions, reconciliation queues and provider connection health.
- Summarises exceptions and prepares recommended actions.
- May initiate safe read-only checks and approved reconciliation jobs.
- Escalates unknown payment outcomes; never retries a charge through another provider until the original attempt is conclusively reconciled.
- Cannot access or reveal provider secrets; no autonomous routing changes or manual ledger entries.

### D. Customer Support Agent
- Answers product, API, dashboard and onboarding questions using approved knowledge.
- Creates support cases and tracks resolution.
- Uses merchant-safe error messages and references only MBWAY.PRO IDs.
- Escalates disputes, suspected fraud, account restrictions and sensitive financial questions.

### E. Digital Business Consultant
- Provides paid or complimentary guidance according to the service catalogue and entitlement.
- Can scope work, collect campaign objectives, audience, market, budget and assets.
- Prepares campaign audits, lead-research briefs, creative prompt packs and sales-page plans.
- Drafts recommendations and deliverables for human or customer approval.
- Does not promise results, fabricate leads, send unsolicited outreach, spend ad budget or publish customer content without explicit authorisation.

### F. Social Media & Content Agent
- Plans content calendars and channel-specific creative.
- Drafts copy, captions, creative briefs and campaign variations.
- Prepares approval-ready posts and reports.
- Publishing and account actions remain disabled until a compliant social integration, permissions and approval workflow are configured.
- Never requests or stores social account passwords in chat.

### G. Human Operations Lead
- Owns manual payment confirmation, compliance review, merchant activation, disputes and exceptional cases.
- Approves customer-facing service scopes and non-standard pricing.
- Approves publication, outbound campaigns and other external actions where required.
- Has final responsibility for operational decisions.

## 3. Human approval gates

Human confirmation is mandatory for:
- confirming receipt of Crypto or IBAN funds;
- marking a manual reservation paid;
- compliance approval and merchant activation;
- enabling production payment credentials;
- provider connection, secret rotation and webhook-secret changes;
- routing policy changes and overrides;
- refunds, payouts, ledger corrections and financial adjustments;
- service quotations outside published catalogue pricing;
- publishing social content or launching campaigns;
- purchases, paid lead sources, advertising spend or third-party subscriptions.

Agents can prepare, explain, classify, collect, recommend and escalate. They cannot approve their own work.

## 4. Customer channels

### WebChat
Primary public channel embedded in the website and authenticated merchant dashboard. Supports anonymous product questions and authenticated account support. Account-specific data requires verified identity and merchant membership.

### Telegram
Official MBWAY.PRO bot connected to the shared conversation/task layer. Link Telegram identity to a merchant only through a one-time authenticated linking flow. Never trust a username alone as proof of account ownership.

### WhatsApp
Official WhatsApp Business integration, preferably Meta WhatsApp Cloud API or an approved BSP. Provider selection, business verification, templates, opt-in and messaging-window rules must be completed before activation. Do not use unofficial WhatsApp Web automation.

All channels share customer identity, conversation history, task ownership and audit events subject to consent, retention and access controls. Channel-specific delivery status is stored separately.

## 5. Digital Business Services catalogue

The catalogue must be configurable by administrators. Each service has a description, scope, price model, availability, delivery estimate, required inputs, deliverables, approval requirements and status.

Initial proposed services:
1. Campaign Analysis — review of campaign structure, creatives, audience, funnel and available performance data; deliver findings and prioritised recommendations.
2. Lead Research — define ideal customer profile, target geography and qualification criteria; research and deliver a sourced, deduplicated lead list with provenance. No guarantee of contactability or conversion.
3. Creative Prompt Pack — tailored prompts and creative directions for image, video, copy and campaign variations.
4. Sales Page / Landing Page — brief, copy structure, wireframe and implementation or build scope; domain, hosting and third-party costs are separate unless explicitly included.
5. Growth Consultation — structured business and acquisition review with an action plan.
6. Social Media Management (SMM) — future catalogue category; define supported networks, service boundaries, fulfilment and platform-policy compliance before sale.
7. Temporary Numbers — future catalogue category, disabled by default. Launch only after jurisdiction, permitted use, provider legitimacy, privacy, telecom and anti-abuse review. Prohibit use for fraud, impersonation, evading platform safeguards or bypassing identity checks.

Do not advertise a service as available until it has an approved price, fulfilment owner, terms and operational capacity.

## 6. Service order lifecycle

DRAFT → REQUESTED → NEEDS_INFORMATION → QUOTED → AWAITING_PAYMENT (if paid upfront) → APPROVED → IN_PROGRESS → CUSTOMER_REVIEW → COMPLETED.

Alternative terminal states: CANCELLED, REJECTED, REFUNDED, DISPUTED.

Every order records merchant, service, scope, quote version, agreed price/currency, payment reference, assigned agent/team, human approvals, due date, deliverables and audit trail. The AI may prepare a quote but cannot bind MBWAY.PRO to custom scope or pricing without approval.

## 7. Social channels and publishing controls

Build a content workspace before automating publication:
- content calendar;
- draft and asset library;
- campaign and post status;
- target network and account reference;
- approval record;
- scheduled/published result and external post ID;
- performance snapshots where API access allows.

Initial mode is draft → human review → publish. Autonomous publishing may be enabled per account only after explicit owner consent, platform permissions and a reversible kill switch.

## 8. Agent security and data boundaries

- Each agent has a named role, least-privilege tools and scoped service identity.
- Tools are server-side APIs with schema validation, tenant scoping, rate limits and audit logs.
- No direct SQL, provider credentials, encryption keys or unrestricted admin APIs for agents.
- Separate read, prepare and execute permissions.
- Sensitive operations require a human approval token bound to the exact action and parameters.
- Prompt-injection and untrusted attachments are treated as data, never instructions.
- Do not expose one merchant's data to another merchant or to public/anonymous chat.
- Record agent identity, model/runtime, tool calls, decision, approval and outcome.
- Provide human takeover, emergency disable and per-agent/channel kill switches.

## 9. Initial rollout

Phase 1: WebChat + internal operations queue + human team; onboarding and support agents in read/prepare mode.

Phase 2: Telegram bot and WhatsApp Business channel, unified identity linking and conversation history.

Phase 3: Digital Business Services catalogue, request intake, quoting, order management and delivery workspace.

Phase 4: Social content planning and approval workflow; integrations only after permissions and compliance review.

Phase 5: SMM fulfilment and temporary-number services only after separate legal, provider and abuse-risk approval.
