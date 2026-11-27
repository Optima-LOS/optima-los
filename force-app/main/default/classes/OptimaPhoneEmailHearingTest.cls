@IsTest
private class OptimaPhoneEmailHearingTest {
    private static void heard(String expected, String speech) {
        Assert.areEqual(expected, OptimaPhoneEmailHearing.fromSpeech(speech), 'heard: ' + speech);
    }

    @IsTest
    static void dictatedAddresses() {
        heard('johnsmith@gmail.com', 'john smith at gmail dot com');
        heard('johnsmith@gmail.com', 'My email is John Smith at the rate gmail dot com.');
        heard('john.smith@gmail.com', 'john dot smith at g mail dot com');
        heard('jhonsmith@yopmail.com', 'j h o n smith at yop mail dot com');
        heard('jhonsmith@yopmail.com', 'jhon smith at top mail dot com and my phone is');
        heard('test_user1@yopmail.com', 'test underscore user1 at yopmail');
        heard('anna@hotmail.com', 'a double n a at hot mail dot com');
        heard('mary-jo@outlook.com', 'it\'s mary dash jo at the rate of out look dot com');
        heard('ana@empresa.com.sv', 'ana arroba empresa punto com punto sv');
    }

    @IsTest
    static void writtenAddressesAreKept() {
        heard('john.smith@gmail.com', 'john.smith@gmail.com.');
        heard('john.smith@gmail.com', 'yes it is john.smith@gmail.com');
    }

    @IsTest
    static void noAddress() {
        heard(null, null);
        heard(null, 'I want the seasonal loan');
        heard(null, 'I am at home');
        heard(null, 'at gmail dot com');
        Assert.areEqual('a@b.com', OptimaPhoneEmailHearing.fromSpeechSafe('a at b dot com'));
    }
}
