@IsTest
private class OptimaPhoneTwimlTest {
    @IsTest
    static void buildsTwimlWithEscapedText() {
        String xml = new OptimaPhoneTwiml('Polly.Mia-Neural', 'es-MX')
            .say('Tom & Jerry <dicen> "hola" y \'adiós\'')
            .dial('+15551234567', 'https://x.test/dialed')
            .hangUp()
            .toXml();

        Assert.isTrue(xml.startsWith('<?xml version="1.0" encoding="UTF-8"?><Response>'));
        Assert.isTrue(xml.contains('<Say voice="Polly.Mia-Neural" language="es-MX">Tom &amp; Jerry &lt;dicen&gt; &quot;hola&quot; y &apos;adiós&apos;</Say>'));
        Assert.isTrue(xml.contains('<Dial timeout="25" method="POST" action="https://x.test/dialed">+15551234567</Dial>'));
        Assert.isTrue(xml.endsWith('<Hangup/></Response>'));
        Assert.areEqual('', OptimaPhoneTwiml.escape(null));
    }

    @IsTest
    static void chooseGathersAKeyOrWordWithPromptsInTheirOwnVoices() {
        String xml = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US')
            .choose('https://x.test/lang', 'English, Español', new List<List<String>>{
                new List<String>{ 'Polly.Joanna-Neural', 'en-US', 'Press 1' },
                new List<String>{ 'Polly.Mia-Neural', 'es-MX', 'Marque 2' }
            })
            .toXml();

        Assert.isTrue(xml.contains('<Gather input="dtmf speech" numDigits="1" timeout="5" speechTimeout="auto" language="en-US" hints="English, Español"'), xml);
        Assert.isTrue(xml.contains('<Say voice="Polly.Joanna-Neural" language="en-US">Press 1</Say><Say voice="Polly.Mia-Neural" language="es-MX">Marque 2</Say></Gather>'), xml);
    }

    @IsTest
    static void warmTransferVerbs() {
        String caller = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US').enqueue('optima-CA9', 'https://x.test/hold', 'https://x.test/after').toXml();
        String hold = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US').pause(8).leave().toXml();
        String staff = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US').joinQueue('optima-CA9').toXml();

        Assert.isTrue(caller.contains('<Enqueue method="POST" waitUrlMethod="POST" waitUrl="https://x.test/hold" action="https://x.test/after">optima-CA9</Enqueue>'), caller);
        Assert.isTrue(hold.contains('<Pause length="8"/><Leave/>'), hold);
        Assert.isTrue(staff.contains('<Dial><Queue>optima-CA9</Queue></Dial>'), staff);
    }

    @IsTest
    static void listenWithoutPromptOnlyGathers() {
        String xml = new OptimaPhoneTwiml('Polly.Mia-Neural', 'es-MX').listen(null, 'https://x.test/turn').toXml();
        Assert.isTrue(xml.contains('<Gather input="speech" language="es-MX"'));
        Assert.isFalse(xml.contains('speechModel'), 'The enhanced phone model is English-only');
        Assert.isTrue(xml.contains('hints="Seasonal Loan'), xml);
        String english = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US').listen('Hi', 'https://x.test/turn').toXml();
        Assert.isTrue(english.contains('speechModel="phone_call" enhanced="true"'), english);
        Assert.isTrue(xml.contains('action="https://x.test/turn"></Gather>'));
    }

    @IsTest
    static void recordsTheNextAnswer() {
        String xml = new OptimaPhoneTwiml('Polly.Joanna-Neural', 'en-US').say('Your email?').record('https://x.test/voice?a=1&b=2').toXml();
        Assert.isTrue(xml.contains('<Say voice="Polly.Joanna-Neural" language="en-US">Your email?</Say><Record action="https://x.test/voice?a=1&amp;b=2" method="POST"'), xml);
        Assert.isTrue(xml.contains('playBeep="false"'), xml);
    }
}
