/**
 * Branded, bilingual transactional emails for the Optima portal (Spanish by default, English
 * when language = 'en'). Sending never throws: failures are logged and reported as false so a
 * mail problem can never roll back a registration or submission.
 */
public without sharing class OptimaEmailService {
    private static final String NAVY = '#0A0045';
    private static final String GREEN = '#8DC63F';
    private static final String LIGHT_BLUE = '#29ACE4';
    private static final String TEXT_COLOR = '#2B2D42';
    private static final String MUTED_COLOR = '#6B6F80';
    private static final String PAGE_BACKGROUND = '#F2F4F8';
    private static final String FONT = 'Arial, Helvetica, sans-serif';
    private static final String DEFAULT_SENDER = 'Optima';
    private static final String DEFAULT_SUPPORT_PHONE = '(503) 2121-0606';
    private static final String DEFAULT_SUPPORT_EMAIL = 'atencionalcliente@optima.com.sv';
    private static final String OTP_FLOW = 'Optima_Send_OTP_Email';

    public static Boolean sendApplicationLink(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        String linkUrl,
        String language
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Continúa tu solicitud ' + applicationNumber + ' | Optima'
            : 'Continue your application ' + applicationNumber + ' | Optima';
        return send(
            toAddress,
            subject,
            buildApplicationLinkHtml(firstName, applicationNumber, productName, linkUrl, spanish),
            buildApplicationLinkText(firstName, applicationNumber, productName, linkUrl, spanish),
            null,
            applicationNumber
        );
    }

    /** Tells the applicant what Optima needs and gives them a fresh link to update the application. */
    public static Boolean sendMoreInformationRequest(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        String requestedItems,
        List<String> documentLines,
        String linkUrl,
        String language
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Necesitamos información adicional para tu solicitud ' + applicationNumber + ' | Optima'
            : 'We need more information for your application ' + applicationNumber + ' | Optima';
        return send(
            toAddress,
            subject,
            buildMoreInfoHtml(firstName, applicationNumber, productName, requestedItems, documentLines, linkUrl, spanish),
            buildMoreInfoText(firstName, applicationNumber, productName, requestedItems, documentLines, linkUrl, spanish),
            null,
            applicationNumber
        );
    }

    public static Boolean sendSubmissionConfirmation(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        String language
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Recibimos tu solicitud ' + applicationNumber + ' | Optima'
            : 'We received your application ' + applicationNumber + ' | Optima';
        return send(
            toAddress,
            subject,
            buildConfirmationHtml(firstName, applicationNumber, productName, spanish),
            buildConfirmationText(firstName, applicationNumber, productName, spanish),
            null,
            applicationNumber
        );
    }

    /** What the approval email states. schedule is null when the product has no policy rate. */
    public class ApprovalTerms {
        public Decimal requestedAmount;
        public Decimal approvedAmount;
        public Integer termMonths;
        public LoanScheduleService.Schedule schedule;
        public String conditions;
        public Integer validityDays;
    }

    /** Approval letter by email (build guide Appendix C): approved amount, installment, rates, fee and conditions. */
    public static Boolean sendApprovalNotice(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        String language
    ) {
        return sendApprovalNotice(toAddress, firstName, applicationNumber, productName, terms, language, null);
    }

    /**
     * Same approval email, with the approval letter PDF attached when one is given. With the letter the
     * email is short (amount, term, installment, next steps) and the PDF carries the details; without it
     * (the PDF failed) the full terms table is sent instead.
     */
    public static Boolean sendApprovalNotice(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        String language,
        Messaging.EmailFileAttachment letter
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Tu crédito ha sido aprobado – solicitud ' + applicationNumber + ' | Optima'
            : 'Your loan has been approved – application ' + applicationNumber + ' | Optima';
        Boolean withLetter = letter != null;
        return send(
            toAddress,
            subject,
            withLetter
                ? buildApprovedWithLetterHtml(firstName, applicationNumber, productName, terms, letter.getFileName(), spanish)
                : buildApprovalHtml(firstName, applicationNumber, productName, terms, spanish),
            withLetter
                ? buildApprovedWithLetterText(firstName, applicationNumber, productName, terms, letter.getFileName(), spanish)
                : buildApprovalText(firstName, applicationNumber, productName, terms, spanish),
            withLetter ? new List<Messaging.EmailFileAttachment>{ letter } : null,
            applicationNumber
        );
    }

    /** Not-approved notice (build guide Appendix C). The internal rejection reason is never sent to the applicant. */
    public static Boolean sendRejectionNotice(
        String toAddress,
        String firstName,
        String applicationNumber,
        String productName,
        String language
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Resultado de tu solicitud ' + applicationNumber + ' | Optima'
            : 'The result of your application ' + applicationNumber + ' | Optima';
        return send(
            toAddress,
            subject,
            buildRejectionHtml(firstName, applicationNumber, productName, spanish),
            buildRejectionText(firstName, applicationNumber, productName, spanish),
            null,
            applicationNumber
        );
    }

    /** One-time passcode email; context is OptimaOtpService.CONTEXT_REGISTRATION, CONTEXT_RESUME or CONTEXT_EXISTING. */
    public static Boolean sendOtpCode(
        String toAddress,
        String firstName,
        String code,
        Integer validityMinutes,
        String language,
        String context
    ) {
        Boolean spanish = isSpanish(language);
        String subject = spanish
            ? 'Tu código de verificación de Optima: ' + code
            : 'Your Optima verification code: ' + code;
        return send(
            toAddress,
            subject,
            buildOtpHtml(firstName, code, validityMinutes, spanish, context),
            buildOtpText(firstName, code, validityMinutes, spanish, context)
        );
    }

    /**
     * Renders the code email onto the verification record (subject, HTML and text). The caller saves the
     * record, then calls sendPreparedOtp. Same content as sendOtpCode.
     */
    public static void prepareOtpEmail(
        Optima_Email_Verification__c verification,
        String firstName,
        String code,
        Integer validityMinutes,
        String language,
        String context
    ) {
        Boolean spanish = isSpanish(language);
        verification.Email_Subject__c = spanish
            ? 'Tu código de verificación de Optima: ' + code
            : 'Your Optima verification code: ' + code;
        verification.Email_Html_Body__c = buildOtpHtml(firstName, code, validityMinutes, spanish, context);
        verification.Email_Text_Body__c = buildOtpText(firstName, code, validityMinutes, spanish, context);
    }

    /**
     * Sends the prepared code email with the Optima_OTP_Code email alert, which counts against the
     * workflow email limit instead of the much smaller single email limit. Falls back to a direct
     * send if the alert cannot run.
     */
    public static Boolean sendPreparedOtp(Optima_Email_Verification__c verification) {
        if (verification == null || verification.Id == null || String.isBlank(verification.Email__c)) {
            return false;
        }
        if (sendResultOverride != null) {
            sendAttempts++;
            return sendResultOverride;
        }
        // The alert template must be rendered by a user who can read the verification record (a website guest
        // cannot), so the send is handed to OptimaOtpEmailTrigger, which runs as an internal user after commit.
        Database.SaveResult published = EventBus.publish(new Optima_OTP_Email__e(Verification_Id__c = verification.Id));
        if (published.isSuccess()) {
            sendAttempts++;
            return true;
        }
        System.debug(LoggingLevel.ERROR, 'Optima OTP email event not published: ' + published.getErrors());
        return send(verification.Email__c, verification.Email_Subject__c, verification.Email_Html_Body__c, verification.Email_Text_Body__c);
    }

    /** Sends the code email of one verification record with the Optima_OTP_Code email alert (from OptimaOtpEmailTrigger). */
    public static Boolean sendOtpAlert(String verificationId) {
        if (String.isBlank(verificationId)) {
            return false;
        }
        try {
            // Apex cannot call an email alert directly; the Optima_Send_OTP_Email flow runs it.
            Flow.Interview interview = Flow.Interview.createInterview(OTP_FLOW, new Map<String, Object>{ 'recordId' => verificationId });
            interview.start();
            String flowError = (String) interview.getVariableValue('errorMessage');
            if (String.isBlank(flowError)) {
                return true;
            }
            System.debug(LoggingLevel.ERROR, 'Optima OTP alert failed: ' + flowError);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima OTP alert failed: ' + e.getMessage());
        }
        // Fallback: send the same rendered email directly.
        List<Optima_Email_Verification__c> rows = [
            SELECT Email__c, Email_Subject__c, Email_Html_Body__c, Email_Text_Body__c
            FROM Optima_Email_Verification__c WHERE Id = :verificationId WITH SYSTEM_MODE
        ];
        return !rows.isEmpty()
            && send(rows[0].Email__c, rows[0].Email_Subject__c, rows[0].Email_Html_Body__c, rows[0].Email_Text_Body__c);
    }

    // Test hooks: a non-null override replaces the real send; sendAttempts counts every attempt.
    @TestVisible
    private static Boolean sendResultOverride;
    @TestVisible
    private static Integer sendAttempts = 0;

    /** Sends without an activity record (the one-time-code emails, which are never logged). */
    @TestVisible
    private static Boolean send(String toAddress, String subject, String htmlBody, String textBody) {
        return send(toAddress, subject, htmlBody, textBody, null, null);
    }

    // Attachments that went with the last send (tests only).
    @TestVisible
    private static List<Messaging.EmailFileAttachment> lastAttachments;

    private static Boolean send(
        String toAddress,
        String subject,
        String htmlBody,
        String textBody,
        List<Messaging.EmailFileAttachment> attachments,
        String applicationNumber
    ) {
        Boolean sent = deliver(toAddress, subject, htmlBody, textBody, attachments);
        if (sent && String.isNotBlank(applicationNumber)) {
            // Shown in the Activity timeline of the application; never blocks the email.
            OptimaEmailActivity.logSent(applicationNumber, toAddress, subject, htmlBody, textBody);
        }
        return sent;
    }

    private static Boolean deliver(
        String toAddress,
        String subject,
        String htmlBody,
        String textBody,
        List<Messaging.EmailFileAttachment> attachments
    ) {
        if (String.isBlank(toAddress)) {
            return false;
        }
        sendAttempts++;
        lastAttachments = attachments;
        if (sendResultOverride != null) {
            return sendResultOverride;
        }
        try {
            Optima_Portal_Setting__mdt settings = OptimaPortalService.getSettings();
            Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
            message.setToAddresses(new List<String>{ toAddress });
            if (attachments != null && !attachments.isEmpty()) {
                message.setFileAttachments(attachments);
            }
            message.setSubject(subject);
            message.setHtmlBody(htmlBody);
            message.setPlainTextBody(textBody);
            message.setCharset('UTF-8');
            message.setSaveAsActivity(false);
            Id orgWideAddressId = findOrgWideAddressId(settings.Org_Wide_Email_Address__c);
            if (orgWideAddressId != null) {
                message.setOrgWideEmailAddressId(orgWideAddressId);
            } else {
                message.setSenderDisplayName(
                    String.isBlank(settings.Sender_Name__c) ? DEFAULT_SENDER : settings.Sender_Name__c
                );
            }
            String replyTo = supportEmail();
            if (Pattern.matches('[^@\\s]+@[^@\\s]+\\.[^@\\s]+', replyTo)) {
                message.setReplyTo(replyTo);
            }
            Messaging.SendEmailResult result = Messaging.sendEmail(
                new List<Messaging.SingleEmailMessage>{ message },
                false
            )[0];
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Optima email not sent: ' + result.getErrors());
            }
            return result.isSuccess();
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Optima email failed: ' + e.getMessage());
            return false;
        }
    }

    // ------------------------------------------------------------------ templates

    @TestVisible
    private static String buildOtpHtml(
        String firstName,
        String code,
        Integer validityMinutes,
        Boolean spanish,
        String context
    ) {
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(otpIntro(spanish, context)) +
            '<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 24px;">' +
            '<tr><td align="center" style="padding:16px 28px;background-color:' + PAGE_BACKGROUND + ';border-left:4px solid ' + GREEN + ';border-radius:6px;">' +
            '<span style="font-family:\'Courier New\', Courier, monospace;font-size:34px;line-height:40px;font-weight:bold;letter-spacing:10px;color:' + NAVY + ';">' +
            esc(code) +
            '</span></td></tr></table>' +
            paragraph(otpExpiry(validityMinutes, spanish)) +
            '<p style="margin:0;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            esc(otpIgnoreNote(spanish)) +
            '</p>';
        String preheader = spanish ? 'Tu código de verificación de Optima' : 'Your Optima verification code';
        return layout(preheader, content, spanish);
    }

    private static String buildOtpText(
        String firstName,
        String code,
        Integer validityMinutes,
        Boolean spanish,
        String context
    ) {
        return greeting(firstName, spanish) +
            '\n\n' +
            otpIntro(spanish, context) +
            '\n\n' +
            code +
            '\n\n' +
            otpExpiry(validityMinutes, spanish) +
            '\n' +
            otpIgnoreNote(spanish) +
            '\n\n' +
            footerText(spanish);
    }

    private static String otpIntro(Boolean spanish, String context) {
        if (context == OptimaOtpService.CONTEXT_RESUME) {
            return spanish
                ? 'Usa este código para retomar tu solicitud en Optima:'
                : 'Use this code to resume your Optima application:';
        }
        if (context == OptimaOtpService.CONTEXT_EXISTING) {
            return spanish
                ? 'Te damos la bienvenida de nuevo. Usa este código para confirmar que eres tú y comenzar tu nueva solicitud en Optima:'
                : 'Welcome back. Use this code to confirm it is you and start your new Optima application:';
        }
        return spanish
            ? 'Usa este código para verificar tu correo y continuar con tu solicitud en Optima:'
            : 'Use this code to verify your email and continue your Optima application:';
    }

    @TestVisible
    private static String otpExpiry(Integer validityMinutes, Boolean spanish) {
        Integer minutes = validityMinutes == null || validityMinutes < 1 ? 10 : validityMinutes;
        String unit = spanish ? (minutes == 1 ? ' minuto' : ' minutos') : (minutes == 1 ? ' minute' : ' minutes');
        return spanish
            ? 'Este código vence en ' + String.valueOf(minutes) + unit + '. Por tu seguridad, no lo compartas con nadie.'
            : 'This code expires in ' + String.valueOf(minutes) + unit + '. For your security, do not share it with anyone.';
    }

    private static String otpIgnoreNote(Boolean spanish) {
        return spanish
            ? 'Si no solicitaste este código, puedes ignorar este correo.'
            : 'If you didn\'t request this code, you can ignore this email.';
    }

    @TestVisible
    private static String buildApplicationLinkHtml(
        String firstName,
        String applicationNumber,
        String productName,
        String linkUrl,
        Boolean spanish
    ) {
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(
                spanish
                    ? 'Gracias por elegir Optima. Usa el siguiente botón para continuar tu solicitud: completa tus datos personales y carga tus documentos.'
                    : 'Thank you for choosing Optima. Use the button below to continue your application: complete your personal details and upload your documents.'
            ) +
            detailsBox(applicationNumber, productName, spanish) +
            button(spanish ? 'Continuar mi solicitud' : 'Continue my application', linkUrl) +
            paragraph(expiryNote(spanish)) +
            '<p style="margin:0 0 16px;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            (spanish
                ? 'Si el botón no funciona, copia y pega este enlace en tu navegador:'
                : 'If the button does not work, copy and paste this link into your browser:') +
            '<br><a href="' + esc(linkUrl) + '" target="_blank" style="color:' + LIGHT_BLUE + ';word-break:break-all;">' +
            esc(linkUrl) +
            '</a></p>' +
            '<p style="margin:0;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            (spanish
                ? 'Si no solicitaste este correo, puedes ignorarlo. No compartas este enlace: da acceso a tu solicitud.'
                : 'If you did not request this email, you can ignore it. Do not share this link: it gives access to your application.') +
            '</p>';
        String preheader = spanish
            ? 'Tu enlace para continuar la solicitud ' + applicationNumber
            : 'Your link to continue application ' + applicationNumber;
        return layout(preheader, content, spanish);
    }

    @TestVisible
    private static String buildMoreInfoHtml(
        String firstName,
        String applicationNumber,
        String productName,
        String requestedItems,
        List<String> documentLines,
        String linkUrl,
        Boolean spanish
    ) {
        String items = '';
        if (String.isNotBlank(requestedItems)) {
            items += '<p style="margin:0 0 8px;font-family:' + FONT + ';font-size:14px;line-height:22px;color:' + TEXT_COLOR + ';white-space:pre-line;">' +
                esc(requestedItems) + '</p>';
        }
        if (documentLines != null && !documentLines.isEmpty()) {
            items += '<p style="margin:8px 0 4px;font-family:' + FONT + ';font-size:13px;font-weight:bold;color:' + NAVY + ';">' +
                (spanish ? 'Documentos para cargar de nuevo:' : 'Documents to upload again:') + '</p><ul style="margin:0;padding-left:20px;">';
            for (String line : documentLines) {
                items += '<li style="font-family:' + FONT + ';font-size:14px;line-height:22px;color:' + TEXT_COLOR + ';">' + esc(line) + '</li>';
            }
            items += '</ul>';
        }
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(
                spanish
                    ? 'Revisamos tu solicitud y necesitamos algo más de información para continuar:'
                    : 'We reviewed your application and need a little more information to continue:'
            ) +
            '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 20px;background-color:' + PAGE_BACKGROUND + ';border-left:4px solid ' + GREEN + ';">' +
            '<tr><td style="padding:14px 18px;">' + items + '</td></tr></table>' +
            detailsBox(applicationNumber, productName, spanish) +
            paragraph(
                spanish
                    ? 'Usa el botón para abrir tu solicitud, cargar lo que falta y enviarla de nuevo. Tus demás datos y documentos siguen guardados.'
                    : 'Use the button to open your application, upload what is missing and send it again. Your other details and documents are kept.'
            ) +
            button(spanish ? 'Actualizar mi solicitud' : 'Update my application', linkUrl) +
            paragraph(expiryNote(spanish)) +
            '<p style="margin:0;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            (spanish
                ? 'No compartas este enlace: da acceso a tu solicitud.'
                : 'Do not share this link: it gives access to your application.') +
            '</p>';
        String preheader = spanish
            ? 'Necesitamos información adicional para tu solicitud ' + applicationNumber
            : 'We need more information for application ' + applicationNumber;
        return layout(preheader, content, spanish);
    }

    private static String buildMoreInfoText(
        String firstName,
        String applicationNumber,
        String productName,
        String requestedItems,
        List<String> documentLines,
        String linkUrl,
        Boolean spanish
    ) {
        String text = greeting(firstName, spanish) + '\n\n' +
            (spanish
                ? 'Revisamos tu solicitud y necesitamos algo más de información para continuar:'
                : 'We reviewed your application and need a little more information to continue:') + '\n';
        if (String.isNotBlank(requestedItems)) {
            text += requestedItems + '\n';
        }
        if (documentLines != null && !documentLines.isEmpty()) {
            text += (spanish ? 'Documentos para cargar de nuevo:' : 'Documents to upload again:') + '\n';
            for (String line : documentLines) {
                text += '- ' + line + '\n';
            }
        }
        return text + '\n' +
            (spanish ? 'Actualiza tu solicitud aquí:' : 'Update your application here:') + '\n' + linkUrl + '\n\n' +
            detailsText(applicationNumber, productName, spanish) + '\n\n' +
            expiryNote(spanish) + '\n\n' +
            footerText(spanish);
    }

    @TestVisible
    private static String buildConfirmationHtml(
        String firstName,
        String applicationNumber,
        String productName,
        Boolean spanish
    ) {
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(
                spanish
                    ? '¡Recibimos tu solicitud! Gracias por confiar en Optima.'
                    : 'We have received your application. Thank you for trusting Optima!'
            ) +
            detailsBox(applicationNumber, productName, spanish) +
            paragraph(
                spanish
                    ? 'Nuestro equipo revisará tu información y se pondrá en contacto contigo pronto para indicarte los siguientes pasos.'
                    : 'Our team will review your information and contact you soon with the next steps.'
            ) +
            paragraph(
                spanish
                    ? 'Guarda tu número de solicitud; te lo pediremos si te comunicas con nosotros.'
                    : 'Keep your application number handy; we will ask for it if you contact us.'
            );
        String preheader = spanish
            ? 'Recibimos tu solicitud ' + applicationNumber
            : 'We received your application ' + applicationNumber;
        return layout(preheader, content, spanish);
    }

    private static String buildApplicationLinkText(
        String firstName,
        String applicationNumber,
        String productName,
        String linkUrl,
        Boolean spanish
    ) {
        return greeting(firstName, spanish) +
            '\n\n' +
            (spanish
                ? 'Gracias por elegir Optima. Continúa tu solicitud en este enlace:'
                : 'Thank you for choosing Optima. Continue your application at this link:') +
            '\n' +
            linkUrl +
            '\n\n' +
            detailsText(applicationNumber, productName, spanish) +
            '\n\n' +
            expiryNote(spanish) +
            '\n\n' +
            footerText(spanish);
    }

    private static String buildConfirmationText(
        String firstName,
        String applicationNumber,
        String productName,
        Boolean spanish
    ) {
        return greeting(firstName, spanish) +
            '\n\n' +
            (spanish
                ? 'Recibimos tu solicitud. Nuestro equipo la revisará y se pondrá en contacto contigo pronto.'
                : 'We have received your application. Our team will review it and contact you soon.') +
            '\n\n' +
            detailsText(applicationNumber, productName, spanish) +
            '\n\n' +
            footerText(spanish);
    }

    /** Label / value rows of the approval terms, in display order. */
    @TestVisible
    private static List<List<String>> approvalRows(ApprovalTerms terms, Boolean spanish) {
        List<List<String>> rows = new List<List<String>>();
        LoanScheduleService.Schedule s = terms.schedule;
        if (terms.requestedAmount != null && terms.requestedAmount != terms.approvedAmount) {
            rows.add(new List<String>{ spanish ? 'Monto solicitado' : 'Requested amount', money(terms.requestedAmount) });
        }
        rows.add(new List<String>{ spanish ? 'Monto aprobado' : 'Approved amount', money(terms.approvedAmount) });
        if (terms.termMonths != null) {
            rows.add(new List<String>{ spanish ? 'Plazo' : 'Term', terms.termMonths + (spanish ? ' meses' : ' months') });
        }
        if (s != null) {
            String installment = money(s.installment);
            if (s.lastInstallment != s.installment) {
                installment += spanish
                    ? ' (última cuota ' + money(s.lastInstallment) + ')'
                    : ' (last installment ' + money(s.lastInstallment) + ')';
            }
            rows.add(new List<String>{ spanish ? 'Cuota mensual' : 'Monthly installment', installment });
            rows.add(new List<String>{ spanish ? 'Número de cuotas' : 'Number of installments', String.valueOf(s.termMonths) });
            rows.add(new List<String>{ spanish ? 'Tasa nominal anual' : 'Nominal annual rate', percent(s.nominalAnnualRatePct) });
            rows.add(new List<String>{ spanish ? 'Tasa Efectiva Anual (TEA)' : 'Effective annual rate (TEA)', percent(s.teaPct) });
            rows.add(new List<String>{ spanish ? 'Total de intereses' : 'Total interest', money(s.totalInterest) });
            rows.add(new List<String>{ spanish ? 'Total a pagar' : 'Total payable', money(s.totalPayable) });
            rows.add(new List<String>{ spanish ? 'Comisión de otorgamiento' : 'Origination fee', money(s.originationFee) });
            rows.add(new List<String>{ spanish ? 'Monto neto a recibir' : 'Net amount to receive', money(s.netDisbursement) });
        }
        if (String.isNotBlank(terms.conditions)) {
            rows.add(new List<String>{ spanish ? 'Condiciones' : 'Conditions', terms.conditions });
        }
        return rows;
    }

    private static String validityNote(ApprovalTerms terms, Boolean spanish) {
        Integer days = terms.validityDays == null || terms.validityDays < 1 ? 30 : terms.validityDays;
        return spanish
            ? 'Esta oferta es válida por ' + days + ' días. Tu asesor de crédito te contactará para la formalización (firma de contrato y pagaré).'
            : 'This offer is valid for ' + days + ' days. Your loan officer will contact you to formalize it (contract and promissory note signature).';
    }

    private static String illustrativeNote(Boolean spanish) {
        return spanish ? 'Documento ilustrativo – PoC.' : 'Illustrative document – PoC.';
    }

    @TestVisible
    private static String buildApprovalHtml(
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        Boolean spanish
    ) {
        String rows = '';
        for (List<String> row : approvalRows(terms, spanish)) {
            rows += '<tr><td style="padding:6px 0;font-family:' + FONT + ';font-size:14px;color:' + MUTED_COLOR + ';">' + esc(row[0]) + '</td>' +
                '<td align="right" style="padding:6px 0;font-family:' + FONT + ';font-size:14px;font-weight:bold;color:' + NAVY + ';">' + esc(row[1]) + '</td></tr>';
        }
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(
                spanish
                    ? 'Nos complace informarte que tu crédito fue aprobado. Estas son las condiciones:'
                    : 'We are pleased to let you know that your loan has been approved. These are the terms:'
            ) +
            '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 20px;background-color:' + PAGE_BACKGROUND + ';border-left:4px solid ' + GREEN + ';">' +
            '<tr><td style="padding:12px 18px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">' + rows + '</table></td></tr></table>' +
            detailsBox(applicationNumber, productName, spanish) +
            paragraph(validityNote(terms, spanish)) +
            '<p style="margin:0;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            esc(illustrativeNote(spanish)) + '</p>';
        String preheader = spanish
            ? 'Tu crédito por ' + money(terms.approvedAmount) + ' fue aprobado'
            : 'Your ' + money(terms.approvedAmount) + ' loan was approved';
        return layout(preheader, content, spanish);
    }

    private static String buildApprovalText(
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        Boolean spanish
    ) {
        String text = greeting(firstName, spanish) + '\n\n' +
            (spanish
                ? 'Nos complace informarte que tu crédito fue aprobado. Estas son las condiciones:'
                : 'We are pleased to let you know that your loan has been approved. These are the terms:') + '\n';
        for (List<String> row : approvalRows(terms, spanish)) {
            text += row[0] + ': ' + row[1] + '\n';
        }
        return text + '\n' +
            detailsText(applicationNumber, productName, spanish) + '\n\n' +
            validityNote(terms, spanish) + '\n' +
            illustrativeNote(spanish) + '\n\n' +
            footerText(spanish);
    }

    private static String approvedHeading(Boolean spanish) {
        return spanish ? '✅ ¡Tu crédito ha sido aprobado!' : '✅ Your loan has been approved!';
    }

    /** "Hello Ana, great news: your Working Capital Loan application AF-… has been approved." */
    private static String approvedIntro(String firstName, String applicationNumber, String productName, Boolean spanish) {
        if (spanish) {
            return greeting(firstName, true) + ' ¡buenas noticias! Tu solicitud ' + applicationNumber +
                (String.isBlank(productName) ? '' : ' de ' + productName) + ' fue aprobada.';
        }
        return greeting(firstName, false) + ' great news: your ' +
            (String.isBlank(productName) ? '' : productName + ' ') + 'application ' + applicationNumber + ' has been approved.';
    }

    /** "12 months · $189.12 per month"; only the parts that are known. */
    private static String paymentLine(ApprovalTerms terms, Boolean spanish) {
        List<String> parts = new List<String>();
        Integer months = terms.termMonths != null ? terms.termMonths : (terms.schedule != null ? terms.schedule.termMonths : null);
        if (months != null) {
            parts.add(months + (spanish ? ' meses' : ' months'));
        }
        if (terms.schedule != null && terms.schedule.installment != null) {
            parts.add(money(terms.schedule.installment) + (spanish ? ' al mes' : ' per month'));
        }
        return String.join(parts, ' · ');
    }

    private static List<String> approvedNextSteps(Boolean spanish) {
        return spanish
            ? new List<String>{ 'Tu asesor de crédito te contactará.', 'Firma el contrato y el pagaré.', 'Recibe tus fondos.' }
            : new List<String>{ 'Your loan officer will contact you.', 'Sign the contract and promissory note.', 'Receive your funds.' };
    }

    private static String approvedValidity(ApprovalTerms terms, Boolean spanish) {
        Integer days = terms.validityDays == null || terms.validityDays < 1 ? 30 : terms.validityDays;
        return spanish ? 'Esta oferta es válida por ' + days + ' días.' : 'This offer is valid for ' + days + ' days.';
    }

    private static String letterAttachedNote(Boolean spanish) {
        return spanish ? 'Tu carta de aprobación está adjunta a este correo' : 'Your approval letter is attached to this email';
    }

    /** Short approval email sent with the approval letter PDF: the letter carries the details. */
    @TestVisible
    private static String buildApprovedWithLetterHtml(
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        String letterName,
        Boolean spanish
    ) {
        String payment = paymentLine(terms, spanish);
        String figures =
            '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 24px;background-color:' + PAGE_BACKGROUND + ';border-left:4px solid ' + GREEN + ';">' +
            '<tr><td style="padding:16px 20px;font-family:' + FONT + ';color:' + TEXT_COLOR + ';">' +
            '<span style="font-size:12px;line-height:18px;letter-spacing:1px;color:' + MUTED_COLOR + ';">' + (spanish ? 'MONTO APROBADO' : 'APPROVED AMOUNT') + '</span>' +
            '<br><strong style="font-size:30px;line-height:40px;color:' + NAVY + ';">' + esc(money(terms.approvedAmount)) + '</strong>' +
            (String.isBlank(payment) ? '' : '<br><span style="font-size:15px;line-height:24px;color:' + TEXT_COLOR + ';">' + esc(payment) + '</span>') +
            '</td></tr></table>';
        String attached =
            '<p style="margin:0 0 24px;font-family:' + FONT + ';font-size:15px;line-height:24px;color:' + TEXT_COLOR + ';">' +
            '📎 ' + esc(letterAttachedNote(spanish)) +
            (String.isBlank(letterName) ? '.' : ' (<strong>' + esc(letterName) + '</strong>).') +
            '</p>';
        String steps = '';
        Integer stepNumber = 1;
        for (String step : approvedNextSteps(spanish)) {
            steps += '<tr><td width="34" valign="top" style="padding:0 0 10px;">' +
                '<span style="display:inline-block;width:24px;height:24px;line-height:24px;border-radius:12px;background-color:' + NAVY + ';color:#FFFFFF;font-family:' + FONT + ';font-size:13px;font-weight:bold;text-align:center;">' + stepNumber + '</span></td>' +
                '<td valign="top" style="padding:2px 0 10px;font-family:' + FONT + ';font-size:15px;line-height:20px;color:' + TEXT_COLOR + ';">' + esc(step) + '</td></tr>';
            stepNumber++;
        }
        String content =
            heading(approvedHeading(spanish)) +
            paragraph(approvedIntro(firstName, applicationNumber, productName, spanish)) +
            figures +
            attached +
            '<h2 style="margin:0 0 12px;font-family:' + FONT + ';font-size:16px;line-height:22px;color:' + NAVY + ';">' + (spanish ? 'Próximos pasos' : 'Next steps') + '</h2>' +
            '<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:0 0 14px;">' + steps + '</table>' +
            paragraph(approvedValidity(terms, spanish)) +
            '<p style="margin:0;font-family:' + FONT + ';font-size:12px;line-height:18px;color:' + MUTED_COLOR + ';">' +
            esc(illustrativeNote(spanish)) + '</p>';
        String preheader = spanish
            ? 'Tu crédito por ' + money(terms.approvedAmount) + ' fue aprobado. Tu carta de aprobación va adjunta.'
            : 'Your ' + money(terms.approvedAmount) + ' loan was approved. Your approval letter is attached.';
        return layout(preheader, content, spanish);
    }

    @TestVisible
    private static String buildApprovedWithLetterText(
        String firstName,
        String applicationNumber,
        String productName,
        ApprovalTerms terms,
        String letterName,
        Boolean spanish
    ) {
        String payment = paymentLine(terms, spanish);
        String text = approvedHeading(spanish) + '\n\n' +
            approvedIntro(firstName, applicationNumber, productName, spanish) + '\n\n' +
            (spanish ? 'Monto aprobado: ' : 'Approved amount: ') + money(terms.approvedAmount) + '\n' +
            (String.isBlank(payment) ? '' : payment + '\n') + '\n' +
            letterAttachedNote(spanish) + (String.isBlank(letterName) ? '.' : ' (' + letterName + ').') + '\n\n' +
            (spanish ? 'Próximos pasos' : 'Next steps') + '\n';
        Integer stepNumber = 1;
        for (String step : approvedNextSteps(spanish)) {
            text += stepNumber + '. ' + step + '\n';
            stepNumber++;
        }
        return text + '\n' +
            approvedValidity(terms, spanish) + '\n' +
            illustrativeNote(spanish) + '\n\n' +
            footerText(spanish);
    }

    @TestVisible
    private static String buildRejectionHtml(String firstName, String applicationNumber, String productName, Boolean spanish) {
        String content =
            heading(greeting(firstName, spanish)) +
            paragraph(
                spanish
                    ? 'Agradecemos tu interés en Optima. Después de evaluar tu solicitud, en este momento no podemos aprobarla.'
                    : 'Thank you for your interest in Optima. After reviewing your application, we are unable to approve it at this time.'
            ) +
            detailsBox(applicationNumber, productName, spanish) +
            paragraph(
                spanish
                    ? 'Tu asesor de crédito puede orientarte sobre otras alternativas y sobre cuándo volver a solicitar.'
                    : 'Your loan officer can guide you on other options and on when to apply again.'
            ) +
            '<p style="margin:0;font-family:' + FONT + ';font-size:13px;line-height:20px;color:' + MUTED_COLOR + ';">' +
            esc(illustrativeNote(spanish)) + '</p>';
        String preheader = spanish ? 'Resultado de tu solicitud ' + applicationNumber : 'The result of your application ' + applicationNumber;
        return layout(preheader, content, spanish);
    }

    private static String buildRejectionText(String firstName, String applicationNumber, String productName, Boolean spanish) {
        return greeting(firstName, spanish) + '\n\n' +
            (spanish
                ? 'Agradecemos tu interés en Optima. Después de evaluar tu solicitud, en este momento no podemos aprobarla. ' +
                  'Tu asesor de crédito puede orientarte sobre otras alternativas y sobre cuándo volver a solicitar.'
                : 'Thank you for your interest in Optima. After reviewing your application, we are unable to approve it at this time. ' +
                  'Your loan officer can guide you on other options and on when to apply again.') + '\n\n' +
            detailsText(applicationNumber, productName, spanish) + '\n\n' +
            illustrativeNote(spanish) + '\n\n' +
            footerText(spanish);
    }

    /** $3,404.14 — fixed US format (El Salvador uses USD), whatever the running user's locale. */
    @TestVisible
    private static String money(Decimal value) {
        if (value == null) {
            return '';
        }
        String plain = value.setScale(2, RoundingMode.HALF_UP).abs().toPlainString();
        String whole = plain.substringBefore('.');
        String grouped = '';
        while (whole.length() > 3) {
            grouped = ',' + whole.right(3) + grouped;
            whole = whole.left(whole.length() - 3);
        }
        return (value < 0 ? '-' : '') + '$' + whole + grouped + '.' + plain.substringAfter('.');
    }

    private static String percent(Decimal value) {
        return value == null ? '' : value.setScale(2, RoundingMode.HALF_UP).toPlainString() + '%';
    }

    // ------------------------------------------------------------------ building blocks

    /** Table-based shell with inline CSS; the header is a text wordmark so no images are loaded. */
    private static String layout(String preheader, String content, Boolean spanish) {
        String phone = supportPhone();
        String email = supportEmail();
        String footer = spanish
            ? '¿Tienes dudas? Llámanos al ' + telLink(phone) + ' o escríbenos a ' + mailLink(email) + '.'
            : 'Questions? Call us at ' + telLink(phone) + ' or email ' + mailLink(email) + '.';
        return '<!DOCTYPE html><html lang="' + (spanish ? 'es' : 'en') + '"><head><meta charset="UTF-8">' +
            '<meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Optima</title></head>' +
            '<body style="margin:0;padding:0;background-color:' + PAGE_BACKGROUND + ';">' +
            '<div style="display:none;max-height:0;overflow:hidden;opacity:0;">' + esc(preheader) + '</div>' +
            '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:' + PAGE_BACKGROUND + ';">' +
            '<tr><td align="center" style="padding:24px 12px;">' +
            '<table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:600px;background-color:#FFFFFF;border-radius:8px;overflow:hidden;">' +
            '<tr><td style="background-color:' + NAVY + ';padding:22px 32px;">' +
            '<span style="font-family:' + FONT + ';font-size:30px;font-weight:bold;letter-spacing:1px;color:#FFFFFF;">optima</span>' +
            '</td></tr>' +
            '<tr><td style="background-color:' + GREEN + ';height:4px;line-height:4px;font-size:0;">&nbsp;</td></tr>' +
            '<tr><td style="padding:32px;font-family:' + FONT + ';font-size:15px;line-height:24px;color:' + TEXT_COLOR + ';">' +
            content +
            '</td></tr>' +
            '<tr><td style="background-color:' + PAGE_BACKGROUND + ';padding:20px 32px;font-family:' + FONT + ';font-size:12px;line-height:18px;color:' + MUTED_COLOR + ';">' +
            footer +
            '<br>&copy; ' + String.valueOf(Date.today().year()) + ' Optima' +
            '</td></tr>' +
            '</table></td></tr></table></body></html>';
    }

    private static String heading(String text) {
        return '<h1 style="margin:0 0 16px;font-family:' + FONT + ';font-size:22px;line-height:30px;color:' + NAVY + ';">' +
            esc(text) +
            '</h1>';
    }

    private static String paragraph(String text) {
        return '<p style="margin:0 0 16px;font-family:' + FONT + ';font-size:15px;line-height:24px;color:' + TEXT_COLOR + ';">' +
            esc(text) +
            '</p>';
    }

    private static String detailsBox(String applicationNumber, String productName, Boolean spanish) {
        String product = String.isBlank(productName)
            ? ''
            : '<br>' + (spanish ? 'Producto: ' : 'Product: ') + '<strong>' + esc(productName) + '</strong>';
        return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 24px;background-color:' + PAGE_BACKGROUND + ';border-left:4px solid ' + LIGHT_BLUE + ';">' +
            '<tr><td style="padding:14px 18px;font-family:' + FONT + ';font-size:14px;line-height:22px;color:' + TEXT_COLOR + ';">' +
            (spanish ? 'Número de solicitud' : 'Application number') +
            '<br><strong style="font-size:20px;color:' + NAVY + ';">' + esc(applicationNumber) + '</strong>' +
            product +
            '</td></tr></table>';
    }

    /** Bulletproof button: the coloured cell stays clickable-looking even when padding on links is ignored. */
    private static String button(String label, String linkUrl) {
        return '<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:0 0 24px;">' +
            '<tr><td align="center" bgcolor="' + GREEN + '" style="border-radius:6px;background-color:' + GREEN + ';">' +
            '<a href="' + esc(linkUrl) + '" target="_blank" style="display:inline-block;padding:14px 32px;font-family:' + FONT + ';font-size:16px;font-weight:bold;color:' + NAVY + ';text-decoration:none;border-radius:6px;">' +
            esc(label) +
            '</a></td></tr></table>';
    }

    private static String detailsText(String applicationNumber, String productName, Boolean spanish) {
        String text = (spanish ? 'Número de solicitud: ' : 'Application number: ') + applicationNumber;
        if (String.isNotBlank(productName)) {
            text += '\n' + (spanish ? 'Producto: ' : 'Product: ') + productName;
        }
        return text;
    }

    private static String footerText(Boolean spanish) {
        return spanish
            ? '¿Tienes dudas? Llámanos al ' + supportPhone() + ' o escríbenos a ' + supportEmail() + '.'
            : 'Questions? Call us at ' + supportPhone() + ' or email ' + supportEmail() + '.';
    }

    @TestVisible
    private static String expiryNote(Boolean spanish) {
        Integer hours = OptimaTokenService.validityHours();
        String duration;
        if (Math.mod(hours, 24) == 0) {
            Integer days = hours / 24;
            duration = String.valueOf(days) + (spanish ? (days == 1 ? ' día' : ' días') : (days == 1 ? ' day' : ' days'));
        } else {
            duration = String.valueOf(hours) + (spanish ? (hours == 1 ? ' hora' : ' horas') : (hours == 1 ? ' hour' : ' hours'));
        }
        return spanish
            ? 'Por tu seguridad, este enlace vence en ' + duration + '. Si vence, puedes pedir uno nuevo en nuestro portal con tu correo y tu número de solicitud.'
            : 'For your security, this link expires in ' + duration + '. If it expires, you can request a new one on our portal with your email and application number.';
    }

    private static String greeting(String firstName, Boolean spanish) {
        String salutation = spanish ? 'Hola' : 'Hello';
        return String.isBlank(firstName) ? salutation + ',' : salutation + ' ' + firstName.trim() + ',';
    }

    private static String telLink(String phone) {
        return '<a href="tel:+' + phone.replaceAll('[^0-9]', '') + '" style="color:' + LIGHT_BLUE + ';text-decoration:none;">' +
            esc(phone) +
            '</a>';
    }

    private static String mailLink(String email) {
        return '<a href="mailto:' + esc(email) + '" style="color:' + LIGHT_BLUE + ';text-decoration:none;">' + esc(email) + '</a>';
    }

    private static String supportPhone() {
        String phone = OptimaPortalService.getSettings().Support_Phone__c;
        return String.isBlank(phone) ? DEFAULT_SUPPORT_PHONE : phone.trim();
    }

    private static String supportEmail() {
        String email = OptimaPortalService.getSettings().Support_Email__c;
        return String.isBlank(email) ? DEFAULT_SUPPORT_EMAIL : email.trim();
    }

    private static Id findOrgWideAddressId(String address) {
        if (String.isBlank(address)) {
            return null;
        }
        String trimmed = address.trim();
        List<OrgWideEmailAddress> addresses = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :trimmed LIMIT 1];
        return addresses.isEmpty() ? null : addresses[0].Id;
    }

    private static Boolean isSpanish(String language) {
        return OptimaPortalService.normalizeLanguage(language) == 'es';
    }

    private static String esc(String value) {
        return value == null ? '' : value.escapeHtml4();
    }
}