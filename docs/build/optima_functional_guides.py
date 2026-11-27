"""Builds the three Optima functional guides (business users, not technical):
    docs/Optima_LOS_Functional_Guide.docx
    docs/Optima_Slack_Agent_Functional_Guide.docx
    docs/Optima_Opti_Agentforce_Functional_Guide.docx

Usage:  python docs/build/optima_functional_guides.py <screenshots dir> <output dir>
A screenshot that is missing from the folder becomes a labelled "screenshot to add" box, so the
guides always build; drop the PNG in the folder (same name) and rebuild to fill it in.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from optima_docx import OptimaDoc, GREY  # noqa: E402

SHOTS = sys.argv[1] if len(sys.argv) > 1 else "screenshots"
OUT = sys.argv[2] if len(sys.argv) > 2 else "."
DIAGRAMS = os.path.join(os.path.dirname(__file__), "diagrams")
VERSION = "1.0"
UPDATED = "23 October 2026"


def shot(d, name, caption, width=17.6):
    path = os.path.join(SHOTS, name + ".png")
    if os.path.exists(path):
        d.image(path, caption, width)
    else:
        d.callout(caption + f"  (file: {name}.png)", fill="F1F0F6", lead="Screenshot to add: ")


def diagram(d, rel, caption, width=17.6):
    path = os.path.join(DIAGRAMS, rel)
    if os.path.exists(path):
        d.image(path, caption, width)


def cover(d, kicker, title, intro):
    d.title(kicker, title, f"Version {VERSION} · {UPDATED} · Optima PoC")
    d.para(intro, after=8)


# =====================================================================================
# 1. LOS Functional Guide
# =====================================================================================
def los_guide():
    d = OptimaDoc("Optima LOS Functional Guide")
    cover(d, "FUNCTIONAL GUIDE", "Optima Loan Origination (LOS)",
          "This guide explains how a loan moves through Optima, from the customer applying on the website to the "
          "final decision in Salesforce. It is written for loan officers, loan managers and anyone presenting the "
          "platform. Each section shows the screen and says what you can do there.")

    d.h1("1. The journey at a glance")
    d.para("Every application follows the same path. The customer does the first part on the website; the loan "
           "team does the rest in Salesforce (and, if they prefer, from Slack).")
    d.steps([
        "**Customer applies on the website.** They pick a product, register with name, email and phone, confirm a "
        "code sent by email, fill in their details and upload their documents.",
        "**The application reaches the loan team.** It goes to the Loan Review queue and is offered to an "
        "available loan officer. The team is also told in Slack.",
        "**The loan officer reviews it.** They check each document against the applicant's details, fetch the "
        "credit grade, and either ask the customer for more information, reject it, or send it to the manager.",
        "**The loan manager decides.** They approve (with the approved amount) or reject. On approval the customer "
        "gets an approval letter by email and becomes an Optima customer.",
        "**The customer is kept informed** by email at each step, and every email is saved on the application.",
    ])
    diagram(d, "loan_journey/apply_submit.png", "Figure 1 - Customer applies and submits")
    diagram(d, "loan_journey/assignment.png", "Figure 2 - The application is assigned to a loan officer")
    diagram(d, "loan_journey/manager.png", "Figure 3 - Manager decision")

    d.h2("Who does what")
    d.table(["Role", "Where they work", "What they do"], [
        ["Customer (applicant)", "Optima website, email", "Applies, uploads documents, answers requests for information, receives the decision."],
        ["Loan Officer", "Salesforce (Optima LOS app), Slack", "Takes applications, verifies documents, fetches the credit grade, sends to the manager, requests information or rejects."],
        ["Loan Manager", "Salesforce, Slack", "Gives the final approval with the approved amount, or rejects."],
        ["Opti (website assistant)", "Website chat", "Answers customer questions about products, documents, payments and Optima; can register a customer. See the Opti guide."],
        ["OptiLoan Agent (Slack)", "Slack", "Lets the loan team check and act on applications by chatting. See the Slack Agent guide."],
    ], [3.6, 4.2, 9.8])

    d.h2("Application statuses")
    d.table(["Status", "What it means", "Who acts next"], [
        ["Registered", "The customer registered and received their secure link.", "Customer"],
        ["In Progress", "The customer is filling in the application.", "Customer"],
        ["Submitted", "The customer submitted; waiting in the Loan Review queue.", "Loan officer"],
        ["Under Review", "A loan officer is reviewing it.", "Loan officer"],
        ["More Information Required", "The officer asked the customer to send or fix something.", "Customer"],
        ["Pending Manager Approval", "The officer approved it and sent it to the manager.", "Loan manager"],
        ["Approved", "Final approval given. Approval letter emailed to the customer.", "-"],
        ["Rejected", "Declined, with the reason recorded.", "-"],
    ], [4.4, 9.4, 3.8])

    # ---------------------------------------------------------------- website
    d.page_break()
    d.h1("2. The customer's side: the Optima website")
    d.h2("2.1 Home page and products")
    d.para("The home page shows Optima's products (loans and the electronic savings account). Customers can filter "
           "by Savings or Loans, open a product to see its details, or start an application with **Apply now**.")
    shot(d, "site_home", "Website home page")
    d.para("Each product page shows the description, benefits, requirements, amounts, terms, starting rate and the "
           "documents needed. All of this comes from the product catalog in Salesforce, so the team updates it in one "
           "place and the website, Opti and Slack all show the same information.")
    shot(d, "site_product", "Product details page")

    d.h2("2.2 Payment calculator")
    d.para("Customers can estimate their monthly payment for any loan by choosing the amount and term. It is an "
           "estimate at the starting rate; the final rate is set during the review.")
    shot(d, "site_calculator", "Monthly payment calculator")

    d.h2("2.3 English and Spanish")
    d.para("The whole website works in English and Spanish. The customer switches with **EN | ES** at the top; the "
           "choice is remembered on their device. Emails follow the language the customer used.")
    shot(d, "site_home_es", "The website in Spanish")

    d.h2("2.4 Registering")
    d.steps([
        "The customer chooses a product and clicks **Apply now**.",
        "They enter first name, last name, email and mobile phone, and accept the privacy consent.",
        "Optima emails a one-time code. The customer types it in to confirm the email is theirs.",
        "The application is created with its number (for example AF-00000026) and the customer receives a secure "
        "link to continue. A Lead is created or updated in Salesforce for the team.",
    ])
    shot(d, "site_registration", "Registration page")

    d.h2("2.5 Filling in the application")
    d.para("The application has three steps. Progress is saved, so the customer can stop and come back.")
    d.bullets([
        ("Personal information: ", "identity (ID number / DUI, optional NIT, date of birth, gender, marital status, "
         "nationality), contact and address, and work or business details with the requested amount and term."),
        ("Documents: ", "the documents the product needs, for example ID front and back, proof of income, proof of "
         "address and business evidence."),
        ("Review & submit: ", "the customer checks everything, confirms the declaration and submits."),
    ])
    shot(d, "site_form_personal", "Step 1 - Personal information")
    d.callout("Applicants must be at least 18 years old. The date-of-birth calendar does not allow a date that makes the "
              "person younger than 18, and the application is also checked again when it is saved.", lead="Age rule: ")
    shot(d, "site_form_dob_error", "Date of birth under 18 is not accepted")
    d.para("On the Documents step each document has its own **Upload** button and shows its status (Pending, Uploaded, "
           "Rejected). Under each button the customer sees the accepted file types and size limit.")
    shot(d, "site_form_documents", "Step 2 - Documents")
    d.callout("PDF, JPG or PNG. Photos up to 20 MB are accepted and are optimised automatically; PDF files can be up to "
              "2 MB. A file of the wrong type or too large is refused straight away with a message explaining why.",
              lead="Upload limits: ")

    d.h2("2.6 Resuming an application")
    d.para("A customer who closed the page can continue at any time from **Resume application** with the email and "
           "application number they registered with. A fresh secure link is emailed to them.")
    shot(d, "site_resume", "Resume application page")

    d.h2("2.7 When the officer asks for more information")
    d.para("If something is missing or a document is not clear, the officer asks for more information. The customer "
           "gets an email that lists exactly what to send or fix, with a link back to their application. Once they "
           "upload again and resubmit, the application returns to the officer who asked.")

    # ---------------------------------------------------------------- Salesforce
    d.page_break()
    d.h1("3. The loan team's side: Salesforce (Optima LOS)")
    d.para("The loan team works in the **Optima LOS** app. There are two versions: the standard app, and the "
           "console version used with Omni-Channel, where new applications are offered to available officers "
           "automatically.")

    d.h2("3.1 Home dashboard")
    d.para("The home page is each person's daily starting point.")
    d.bullets([
        ("Greeting and search: ", "a summary line of what needs you today, and a search box to find any application, "
         "applicant or email."),
        ("Tiles: ", "My queue, Documents to verify, Overdue (waiting more than 48 hours) and My decisions this week."),
        ("My work: ", "your applications with document progress, how long they have waited, and the next step button "
         "(for example **Start review** or **Send to manager**). Tabs show the Team's work and applications Waiting on "
         "applicant."),
        ("My tasks: ", "your open tasks for the next 7 days, linked to their application. Tick a task to complete it."),
        ("Loan Origination Pipeline: ", "how many applications are in each status, the value in review, approvals this "
         "month and the average time to a decision."),
        ("Loan calculator: ", "the same payment calculator the customer sees, with fixed instalment or fixed principal."),
    ])
    shot(d, "los_home", "Optima LOS home dashboard")

    d.h2("3.2 Finding applications")
    d.para("Open **Application Forms** in the menu to see all applications, or use the search on the home page. Leads, "
           "Applicants, Accounts and Products have their own tabs.")
    shot(d, "los_app_list", "Application Forms list")

    d.h2("3.3 The application page")
    d.para("Everything needed to review one application is on one page.")
    d.bullets([
        ("Header: ", "application number, status, credit grade, when it was submitted and who owns it, with "
         "**Change owner**, **Edit** and **Fetch Credit Grade**."),
        ("Status path: ", "where the application is (Registered → In Progress → Submitted → Under Review → Manager "
         "Approval → Approved), and the button for the next step."),
        ("Review Readiness: ", "a checklist: required documents uploaded and verified, email verified, consent given, "
         "profile complete. When everything is green the application shows **Ready for Decision**."),
        ("Borrower & loan: ", "the applicant, requested amount and term, income and segment."),
        ("Documents: ", "each document with its status and a preview, and the **Verify Documents** button."),
        ("Review: ", "the officer and manager on the application, and the history of decisions."),
        ("Activity: ", "every email sent to the customer about this application (registration link, submission "
         "confirmation, information requests, approval and rejection), with the full text. One-time codes are not "
         "logged."),
    ])
    shot(d, "los_app_review", "An application under review")

    d.h2("3.4 Verifying documents")
    d.para("**Verify Documents** opens a side-by-side screen: the applicant's details on the left, the document in the "
           "middle (zoom, rotate, open in a new tab) and a checklist on the right.")
    d.steps([
        "Compare the document with the applicant: name matches, date of birth matches, ID number matches, clear and "
        "not expired.",
        "If everything matches, the document is marked **Verified**. If not, tick **Reject this document**; the reason "
        "is recorded and can be sent to the customer.",
        "Move through the documents with **Next Document**, then **Save**.",
        "From the same screen you can **Request More Information** from the customer or **Reject Application**.",
    ])
    shot(d, "los_verify_documents", "Document verification screen")

    d.h2("3.5 Credit grade")
    d.para("Before sending an application to the manager, the officer clicks **Fetch Credit Grade**. Optima's business "
           "rules calculate the grade (for example A1) from the applicant's information and show it in the header.")

    d.h2("3.6 Decisions")
    d.table(["Decision", "Who", "What is needed", "What happens"], [
        ["Submit for manager review", "Loan officer", "All required documents verified and the credit grade fetched.",
         "Status becomes Pending Manager Approval; the application goes to the Manager Approval queue; the managers are told in Slack."],
        ["Request more information", "Loan officer", "A description of what the customer must send or fix.",
         "Status becomes More Information Required; the customer gets an email with the list and a link."],
        ["Reject", "Loan officer or manager", "A rejection reason.",
         "Status becomes Rejected; the customer gets a rejection email."],
        ["Final approval", "Loan manager", "The approved amount (and an optional comment).",
         "Status becomes Approved; the customer receives the approval letter by email; the Lead becomes a customer account."],
    ], [3.4, 2.8, 4.6, 6.8])
    shot(d, "los_app_approved", "An approved application with its decision history")

    d.h2("3.7 How applications reach the right person")
    d.bullets([
        ("Loan Review queue: ", "every submitted application lands here."),
        ("Omni-Channel: ", "officers who are online (status Available) are offered new applications automatically, up to "
         "their capacity."),
        ("Start review: ", "when an officer starts work on a queued application, it becomes theirs."),
        ("Manager Approval queue: ", "applications sent to the manager wait here for any loan manager."),
        ("Resubmissions: ", "when the customer sends the requested information, the application goes back to the officer "
         "who asked for it."),
    ])

    d.h2("3.8 Leads, customers and opportunities")
    d.para("Each registration creates or updates a **Lead** with the customer's contact details and their latest "
           "application. Each application also has an **Opportunity** that follows its status, so the pipeline can be "
           "reported like any sales pipeline.")
    d.para("The customer page brings everything about one person together: total approved, applications, what is in "
           "review and the open pipeline; their profile and business; their loan applications and opportunities; and "
           "the activity timeline. Identity documents are masked and only linked once a loan is approved.")
    shot(d, "los_lead", "Customer page: profile, business, applications and opportunities")

    d.h2("3.9 Products")
    d.para("The product catalog (amounts, terms, starting rates, minimum age, requirements and the documents each "
           "product needs) is kept in Salesforce under **Products**, in English and Spanish. Changes appear on the "
           "website, in Opti and in Slack straight away.")
    shot(d, "los_product", "Product page in Salesforce")

    d.h2("3.10 Working in Spanish")
    d.para("Users whose Salesforce language is Spanish see the Optima LOS screens in Spanish: the home dashboard, "
           "the application page and its decisions, document verification, leads and products, and the field and "
           "status names. Each person sets this in their own Salesforce settings (**Settings → Language & Time "
           "Zone**).")

    d.h1("4. Notifications")
    d.table(["Event", "Customer is told by", "Loan team is told by"], [
        ["Registered", "Email with secure link", "-"],
        ["Submitted", "Confirmation email", "Slack channel post with Assign to me"],
        ["More information requested", "Email with what to send and a link", "-"],
        ["Customer uploads / resubmits", "-", "Slack message to the officer; channel post"],
        ["Sent to manager", "-", "Slack post with Approve / Reject"],
        ["Approved / rejected", "Email (approval letter attached)", "Slack post; message to the officer"],
        ["Every morning", "-", "Slack daily digest of what needs you today"],
    ], [4.4, 5.6, 7.6])
    d.para("The Slack side is explained in the Slack Agent Functional Guide.", color=GREY, italic=True)
    d.save(os.path.join(OUT, "Optima_LOS_Functional_Guide.docx"))


# =====================================================================================
# 2. Slack Agent Functional Guide
# =====================================================================================
def slack_guide():
    d = OptimaDoc("Optima Slack Agent Functional Guide")
    cover(d, "FUNCTIONAL GUIDE", "OptiLoan Agent in Slack",
          "The OptiLoan Agent brings Optima's loan work into Slack. The team is told the moment something changes, "
          "can act with one click, and can ask about applications in plain English or Spanish. Every action is saved "
          "in Salesforce as the person who did it, with the same rules as the Salesforce screens.")

    d.h1("1. What you get in Slack")
    d.table(["Part", "Where", "What it does"], [
        ["Team channel", "#loan-review", "A post for every important change, with buttons: Assign to me, Approve, Reject."],
        ["Personal messages", "Chat with OptiLoan Agent", "Messages about your own work: assigned to you, customer uploaded or resubmitted, manager decision."],
        ["Daily digest", "Chat with OptiLoan Agent, 8:00 every morning", "What needs you today, with the same buttons."],
        ["Chat with the agent", "Chat with OptiLoan Agent, or @OptiLoan Agent in a channel thread", "Ask questions and make decisions in plain language."],
        ["Home dashboard", "OptiLoan Agent → Home tab", "Your personal loan dashboard: numbers, your applications, unassigned work, approvals."],
    ], [3.4, 5.2, 9.0])
    d.callout("Your Slack email must be the same as your Salesforce email. That is how the agent knows who you are and "
              "what you are allowed to do (loan officer, loan manager or both).", lead="Who can use it: ")

    d.h1("2. The team channel: #loan-review")
    d.h2("New application")
    d.para("A few seconds after a customer submits, the channel gets a **New Loan Application Submitted** post with "
           "the applicant's name, product and requested amount, a link to open it in Salesforce, and an **Assign to "
           "me** button. For privacy only the name is shown, never ID numbers or contact details.")
    shot(d, "slack_new_post", "New application post with Assign to me")
    d.para("Click **Assign to me** and the application is yours. The post updates to show who took it, so nobody else "
           "picks it up.")

    d.h2("Other posts")
    d.bullets([
        ("Resubmitted: ", "the customer sent the information that was requested."),
        ("Pending Manager Approval: ", "with **Approve** and **Reject** buttons for managers."),
        ("Approved / Rejected / More Information Required: ", "so the whole team sees the outcome."),
    ])

    d.h2("Asking about a post in its thread")
    d.para("Open the thread on any post and write to the agent with **@OptiLoan Agent**. You don't need the application "
           "number; the agent knows it from the post.")
    d.code("@OptiLoan Agent give me a full summary\n@OptiLoan Agent are all documents verified?\n"
           "@OptiLoan Agent send this for manager review\n@OptiLoan Agent yes")
    shot(d, "slack_thread_summary", "Summary card in a post's thread, with the AI assessment")

    d.h2("Manager approval pop-up")
    d.para("When a manager clicks **Approve** or **Reject**, a pop-up opens. It shows the loan summary and the AI "
           "assessment first, so the manager sees everything before deciding, then asks for the approved amount and a "
           "comment (or the rejection reason). After saving, the post shows who decided and the amount.")
    shot(d, "slack_approve_popup", "Approve pop-up with the loan summary")

    d.h1("3. Personal messages")
    d.table(["Message", "Who gets it", "When"], [
        ["Assigned to you", "The officer", "Someone else gives them an application."],
        ["Documents uploaded / application resubmitted", "The application's officer", "The customer acted on their application."],
        ["Decision", "The officer who sent it to the manager", "The manager approved or rejected it."],
    ], [5.6, 5.0, 7.0])
    shot(d, "slack_dm", "A personal message from the OptiLoan Agent")

    d.h1("4. The daily digest")
    d.para("Every morning at 8:00 each loan officer and manager gets a short message: one line with what needs them "
           "today, then cards to act on. Officers see their oldest applications and unassigned ones (**Assign to me**); "
           "managers see approvals waiting (**Approve** / **Reject**). With nothing to do, it simply says all clear.")
    shot(d, "slack_digest", "Morning digest")

    d.h1("5. Chatting with the agent")
    d.para("Open the chat with **OptiLoan Agent** and write as you would to a colleague. There are no commands to learn. "
           "You can write in English or Spanish and it answers in the same language.")
    d.h2("Things you can ask")
    d.table(["You want to…", "For example"], [
        ["See your work", "What should I work on today? · Anything overdue? · ¿Qué tengo pendiente para hoy?"],
        ["See the team's work", "What's waiting for review? · List the applications that are rejected · Which loans were approved?"],
        ["Find an application", "Find Carlos's application · Look up AF-12"],
        ["Check one application", "What's the status of AF-21? · Is the documentation complete? · What's missing?"],
        ["Get a summary", "Give me a quick summary · Catch me up on AF-21 · Dame un resumen de AF-18"],
        ["Take an application", "I'll take AF-21 · Assign AF-21 to me"],
        ["Send to the manager", "Send it for manager review"],
        ["Ask the customer for something", "The ID photo is blurry, ask the applicant to upload a clearer one"],
        ["Reject", "Reject AF-24 because the income could not be verified"],
        ["Approve (managers)", "Approve AF-21 for $5,000"],
    ], [4.6, 13.0])
    shot(d, "slack_chat", "Talking to the agent in the chat")

    d.h2("It remembers what you are talking about")
    d.para("After you ask about an application, you can keep going without repeating the number:")
    d.code("Find Carlos's application\nWhat's the status?\nIs the documentation complete?\nGive me a quick summary")

    d.h2("It always asks before changing anything")
    d.para("For anything that changes an application (send to manager, approve, reject, request information) the agent "
           "first shows what it will do and asks you to confirm. Reply **yes** (or **sí**) to go ahead, or **no** to "
           "cancel. If something is missing, such as a rejection reason, it asks for it instead of guessing.")
    d.code("Reject AF-24\n→ What is the reason? For example: reject AF-24 because the income could not be verified.")
    d.callout("The same rules as in Salesforce apply. For example an application cannot go to the manager until all "
              "required documents are verified and the credit grade is fetched; the agent explains what is missing.",
              lead="Rules: ")

    d.h1("6. The Home tab")
    d.para("Open **OptiLoan Agent** and click **Home** for your personal loan dashboard. It is the same information as "
           "the Salesforce home page and updates by itself whenever an application changes.")
    d.bullets([
        ("Your numbers: ", "applications in your queue, overdue, documents to verify."),
        ("Your applications: ", "with document progress and the next step."),
        ("Unassigned applications: ", "take one with **Assign to me**."),
        ("Waiting on customers and tasks: ", "who owes information, and your tasks due."),
        ("Managers: ", "approvals waiting with **Approve** / **Reject**, the month's numbers and the team pipeline."),
    ])
    shot(d, "slack_home", "Home tab")

    d.h1("7. Privacy and safety")
    d.bullets([
        "Only the applicant's name is shared in Slack. ID numbers and documents never leave Salesforce.",
        "Every action runs as the person who did it, with their Salesforce permissions, and is recorded on the application.",
        "Decisions always need a confirmation, and a pending confirmation expires after 10 minutes.",
    ])
    d.save(os.path.join(OUT, "Optima_Slack_Agent_Functional_Guide.docx"))


# =====================================================================================
# 3. Opti Agentforce Functional Guide
# =====================================================================================
def opti_guide():
    d = OptimaDoc("Optima Opti Agentforce Functional Guide")
    cover(d, "FUNCTIONAL GUIDE", "Opti: Optima's website assistant",
          "Opti is Optima's virtual assistant on the website, built with Salesforce Agentforce. It answers customers "
          "at any time, in English or Spanish, about Optima's products, requirements, payments and services, and can "
          "help them start an application.")

    d.h1("1. Where customers find Opti")
    d.para("Opti is the round chat button at the bottom right of every page of the Optima website. Clicking it opens "
           "the chat with a short welcome in English and Spanish.")
    shot(d, "opti_welcome", "Opti chat open on the website")

    d.h1("2. What Opti can help with")
    d.table(["Topic", "What the customer can ask", "Where the answer comes from"], [
        ["Products", "Which loans or savings accounts Optima offers, by type (loan, savings) or by need (business, personal).", "Product catalog in Salesforce"],
        ["Product details", "Description, benefits, requirements, minimum age, amounts, terms, starting rate and documents needed. Comparisons between products.", "Product catalog in Salesforce"],
        ["Payment estimate", "How much they would pay each month for an amount and term.", "Optima's payment calculation at the starting rate"],
        ["Applying", "How and where to apply, how to continue an application, or register right in the chat.", "Registration and resume links; in-chat registration"],
        ["About Optima", "Who Optima is, regulation and deposit insurance, branches and hours, remittances and loan payments, contact details, complaints.", "Approved Optima information"],
    ], [3.2, 9.0, 5.4])

    d.h1("3. Example conversations")
    d.h2("Exploring products")
    d.code("Hi, what can you help me with?\nWhat loans do you have for my small business?\nTell me about the Working Capital Loan\n"
           "What documents do I need to apply?")
    shot(d, "opti_products", "Opti lists Optima's loans")
    shot(d, "opti_details", "Details of one product")

    d.h2("Estimating a payment")
    d.code("How much would I pay each month for $3,000 over 24 months on the Working Capital Loan?")
    d.para("Opti gives the estimate at the product's starting rate and says clearly that the final rate and payment are "
           "confirmed during the review. If a value is missing (amount, term or product) it asks for it first.")
    shot(d, "opti_estimate", "Monthly payment estimate")

    d.h2("Questions about Optima")
    d.code("Is my money safe with Optima?\nWhich branches do you have, and what are the hours?")
    shot(d, "opti_about", "General information about Optima")

    d.h2("In Spanish")
    d.para("Customers simply write in Spanish and Opti answers fully in Spanish, including product names. If they "
           "switch language, Opti switches with them.")
    d.code("¿Qué necesito para solicitar un crédito de temporada?")
    shot(d, "opti_spanish", "Opti answering in Spanish")

    d.h1("4. Applying through Opti")
    d.para("When the customer is ready, Opti gives the application link and offers to register them right in the chat.")
    d.steps([
        "Opti asks which product they want (and lists them if they are unsure).",
        "It asks for first name, last name, email and mobile phone only.",
        "It shows the privacy consent and asks the customer to agree.",
        "It lists all the details on separate lines and asks the customer to confirm.",
        "Optima emails a one-time code; the customer types it into the chat.",
        "The application is created and the customer receives their secure link to continue on the website, exactly "
        "as if they had registered on the registration page. The loan team then works on it as described in the LOS "
        "guide.",
    ])
    shot(d, "opti_apply", "Opti offering to register the customer")
    d.para("To continue an application they already started, Opti gives the **Resume application** link, where they "
           "enter the email and application number they registered with.")

    d.h1("5. What Opti will not do")
    d.bullets([
        "It never promises that a customer will be approved, and always says rates shown are starting rates.",
        "It only gives information from Optima's product catalog and approved Optima information. If it does not know "
        "something (for example an account balance or the status of a specific application) it says so and gives the "
        "call center number (503) 2121-0606.",
        "It never asks for ID numbers, income, passwords or card numbers in the chat.",
        "It does not mix English and Spanish in one answer.",
    ])

    d.h1("6. Keeping Opti up to date")
    d.para("Opti reads products, rates, amounts, terms, minimum age and required documents from the product catalog in "
           "Salesforce. When the team updates a product there, Opti, the website and the Slack agent all show the new "
           "information straight away, with no change to Opti itself.")
    d.save(os.path.join(OUT, "Optima_Opti_Agentforce_Functional_Guide.docx"))


if __name__ == "__main__":
    los_guide()
    slack_guide()
    opti_guide()
