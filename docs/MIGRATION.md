# Moving Optima to a new org

Source org: `vscodeOrg` (ksquare7.my.salesforce.com, FSC Enterprise trial, ends 14 Nov 2026).
Backup taken 19 Oct 2026.

## What is in this repository

| Path | Contents |
|---|---|
| `force-app/` | Everything Optima, retrieved from the org with `manifest/optima.xml` (237 components): objects and fields, Apex, LWCs, permission sets, page layouts and record pages, the Optima site, the website chat (MIAW), the Opti agent and its actions, the loan review agent, email template and alert, Slack integration. |
| `manifest/optima.xml` | The list of Optima components. Use it to deploy. |
| `manifest/org_full.xml` | Every unmanaged component in the old org (includes the trial's sample apps). |
| `backup/org_full_2026-10-19/` | Full archive of the old org in metadata format. Safety net only, do not deploy it as is. Kept on this machine only (git-ignored) because it contains credentials. |
| `data/optima/` | Optima products (website content, limits, rates) with their product documents, verification rules, document categories. |

## 1. Prepare the new org

The new org needs the same features, or the deploy fails:

- Financial Services Cloud (Document Checklist Item, Applicant, Application Form)
- Experience Cloud (Digital Experiences enabled, a domain for sites)
- Einstein / Agentforce turned on, with Agentforce Service Agent licences
- Messaging for In-App and Web, Omni-Channel
- Product2 Family picklist value `Optima`

## 2. Replace old-org values (36 places in 22 files)

Search for `ksquare7`, `khateeja`, `C0CADS14Y3W` and `theksquaregroup` and replace them with the new org's values.

| Value | Where | Replace with |
|---|---|---|
| `https://ksquare7.my.site.com/OptimaPoC` | `OptimaRegisterApplicantAction.cls`, Opti topics (`genAiPlugins/Optima_Products`, `Optima_Apply_Resume`, planner bundle), chat branding image URLs | new site URL |
| `ksquare7.my.site.com`, `ksquare7.my.salesforce-scrt.com`, `ksquare7.my.salesforce.com` | `cspTrustedSites/`, `corsWhitelistOrigins/`, `sites/ESW_MIAW_Channel_…` framing list | new org domains |
| `khateeja.k@theksquaregroup.com` | `workflows/Optima_Email_Verification__c` (OTP alert sender), `customMetadata/Optima_Portal_Setting.Default` | the new org-wide email address |
| `C0CADS14Y3W` | `SlackNotificationService.cls` (+ test) | Slack channel ID |
| `loan_product_assistance…@theksquaregroup.com` | `bots/Loan_Product_Assistance` (agent user) | the new agent user's username |
| Site and network names | `networks/`, `sites/`, `digitalExperiences/` | keep, or rename consistently |

## 3. Deploy in this order

```
sf org login web --alias newOrg
# 1. data model and settings
sf project deploy start -o newOrg -m CustomObject -m CustomField -m CustomMetadata -m CustomPermission -m DocumentCategory
# 2. code, pages, permissions
sf project deploy start -o newOrg -m ApexClass -m ApexTrigger -m LightningComponentBundle -m StaticResource -m PermissionSet -m Layout -m FlexiPage -m CustomTab -m CustomApplication -m ListView --test-level RunLocalTests
# 3. email, Slack, automation
sf project deploy start -o newOrg -m EmailTemplate -m Workflow -m Flow -m RemoteSiteSetting -m NamedCredential -m ExternalCredential
# 4. site and chat (after Experience Cloud is enabled)
sf project deploy start -o newOrg -m Network -m CustomSite -m DigitalExperienceBundle -m NavigationMenu -m CspTrustedSite -m CorsWhitelistOrigin
sf project deploy start -o newOrg -m Queue -m QueueRoutingConfig -m ServicePresenceStatus -m MessagingChannel -m EmbeddedServiceConfig -m BrandingSet
# 5. agents (after creating the agent user, see step 4)
sf project deploy start -o newOrg -m GenAiFunction -m GenAiPlugin -m GenAiPlannerBundle -m Bot -m AiAuthoringBundle --api-version 66.0
```

## 4. Manual steps (cannot be deployed)

1. Org-wide email address: add and verify it (Setup > Organization-Wide Addresses).
2. Slack: re-enter the bot token in External Credential `Slack_Bot_Credential` (use a new, rotated token). In this repository the token is replaced by `REPLACE_WITH_SLACK_BOT_TOKEN`; never commit the real one.
3. Opti agent user: create it in Agent Builder, assign permission set `Optima_Customer_Agent`.
4. Assign `Optima_Loan_Agent_Access`, `Optima_Loan_Officer`, `Optima_Loan_Manager` to reviewers; `Optima_Portal_Guest` / `Optima_Portal_Guest_Standard_Objects` to the site guest user.
5. Activate and publish the Optima site; publish the Embedded Service deployment `MIAW_Channel`; activate the Opti agent and connect it to the messaging channel (routing: Agentforce Service Agent = Opti).
6. Agent Builder > Opti > Language: add Spanish.

## 5. Load data

```
sf data import tree -o newOrg --files data/optima/products-Product2-Product_Document__c.json
```

Then create the document categories from `data/optima/document_categories.json` and the verification rules from `data/optima/verification_rules.json` (rules are keyed by product code + document code; `scripts/apex/setup_product_documents.apex` recreates them, or load them with a small script).

## 6. Test

- Website: register (email code), personal info, upload, submit.
- Salesforce: verification workspace, approval blocked until documents are verified, Slack messages.
- Opti chat: products, payment estimate, register with email code, resume link, English and Spanish.
