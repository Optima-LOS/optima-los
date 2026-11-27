/**
 * Turns an email address as speech recognition wrote it ("john smith at the rate g mail dot com",
 * "j h o n at yop mail dot com") into the address itself (johnsmith@gmail.com, jhon@yopmail.com).
 * The phone line adds the result to what it sends Opti, so Opti doesn't have to rebuild the address from words.
 */
public with sharing class OptimaPhoneEmailHearing {
    private static final Pattern EMAIL_PATTERN = Pattern.compile('[a-z0-9._%+\\-]+@[a-z0-9\\-]+(\\.[a-z0-9\\-]+)*\\.[a-z]{2,}');

    /** Spoken forms of the @ sign, longest first. */
    private static final List<String> AT_WORDS = new List<String>{
        'at the rate of', 'at the rate', 'at rate', 'at sign', 'at symbol', 'arroba', 'at'
    };
    /** Words that end the address on the right ("... dot com and my phone is ..."). */
    private static final Set<String> STOP_AFTER = new Set<String>{ 'and', 'my', 'please', 'thanks', 'thank', 'phone', 'number', 'name', 'is', 'y', 'mi' };
    /** Words that start the address on the left ("my email is ..."). */
    private static final Set<String> STOP_BEFORE = new Set<String>{
        'is', 'its', 'it\'s', 'email', 'e-mail', 'mail', 'address', 'my', 'the', 'es', 'correo', 'mi', 'sure', 'yes', 'ok', 'okay', 'so', 'uh', 'um'
    };
    /** Providers as speech recognition tends to write them, with the real domain. */
    private static final Map<String, String> PROVIDERS = new Map<String, String>{
        'g mail' => 'gmail', 'gee mail' => 'gmail', 'jimail' => 'gmail', 'g-mail' => 'gmail', 'gmail' => 'gmail',
        'hot mail' => 'hotmail', 'hotmail' => 'hotmail',
        'out look' => 'outlook', 'outlook' => 'outlook',
        'yahoo' => 'yahoo', 'ya who' => 'yahoo',
        'i cloud' => 'icloud', 'icloud' => 'icloud',
        'yop mail' => 'yopmail', 'yap mail' => 'yopmail', 'yo mail' => 'yopmail', 'top mail' => 'yopmail', 'hop mail' => 'yopmail',
        'yup mail' => 'yopmail', 'yopmail' => 'yopmail',
        'mailinator' => 'mailinator', 'mail inator' => 'mailinator', 'maildrop' => 'maildrop', 'mail drop' => 'maildrop'
    };
    /** Providers whose domain is .com when the caller doesn't say it. */
    private static final Set<String> DOT_COM = new Set<String>{ 'gmail', 'hotmail', 'outlook', 'yahoo', 'icloud', 'yopmail', 'mailinator' };

    /** fromSpeech that never throws: a problem here must not break the call. */
    public static String fromSpeechSafe(String heard) {
        try {
            return fromSpeech(heard);
        } catch (Exception e) {
            return null;
        }
    }

    /** The email address in what the caller said, or null when there is none. */
    public static String fromSpeech(String heard) {
        if (String.isBlank(heard)) {
            return null;
        }
        String text = ' ' + heard.toLowerCase().replaceAll('[,;!?]', ' ').normalizeSpace() + ' ';
        // An address already written with @ (or dictated with "at")
        if (!text.contains('@')) {
            for (String at : AT_WORDS) {
                if (text.contains(' ' + at + ' ')) {
                    text = text.replaceFirst(' ' + at + ' ', ' @ ');
                    break;
                }
            }
        }
        if (!text.contains('@')) {
            return null;
        }
        text = text.replace('@', ' @ ').normalizeSpace();
        List<String> left = text.substringBefore('@').trim().split(' ');
        List<String> right = text.substringAfter('@').trim().split(' ');

        // Local part: the words just before the @, stopping at "is", "my email" and the like.
        Integer first = left.size();
        while (first > 0) {
            String word = left[first - 1].removeEnd('.');
            if (String.isBlank(word) || STOP_BEFORE.contains(word)) {
                break;
            }
            first--;
        }
        List<String> local = new List<String>();
        for (Integer i = first; i < left.size(); i++) {
            local.add(left[i]);
        }
        // Domain: the words after the @, up to "and my phone ..." or the end.
        List<String> domain = new List<String>();
        for (String word : right) {
            if (STOP_AFTER.contains(word)) {
                break;
            }
            domain.add(word);
        }
        String localPart = spokenToText(String.join(local, ' '));
        String domainPart = provider(spokenToText(String.join(domain, ' '), true));
        if (String.isBlank(localPart) || String.isBlank(domainPart)) {
            return null;
        }
        String email = (localPart + '@' + domainPart).removeEnd('.');
        return EMAIL_PATTERN.matcher(email).matches() ? email : null;
    }

    private static String spokenToText(String words) {
        return spokenToText(words, false);
    }

    /** Joins spoken words into address text: dot, underscore, dash, "double o", spelled letters. */
    private static String spokenToText(String words, Boolean isDomain) {
        String s = ' ' + words.normalizeSpace() + ' ';
        s = s.replace(' dot ', ' . ').replace(' period ', ' . ').replace(' point ', ' . ').replace(' punto ', ' . ');
        s = s.replace(' underscore ', ' _ ').replace(' under score ', ' _ ').replace(' guion bajo ', ' _ ');
        s = s.replace(' dash ', ' - ').replace(' hyphen ', ' - ').replace(' minus ', ' - ').replace(' guion ', ' - ');
        s = s.replaceAll(' double ([a-z0-9]) ', ' $1$1 ').replaceAll(' triple ([a-z0-9]) ', ' $1$1$1 ');
        if (isDomain) {
            for (String heard : PROVIDERS.keySet()) {
                s = s.replace(' ' + heard + ' ', ' ' + PROVIDERS.get(heard) + ' ');
            }
        }
        return s.replaceAll('\\s+', '').replaceAll('\\.{2,}', '.').removeStart('.');
    }

    /** "gmail" alone becomes gmail.com for the big providers. */
    private static String provider(String domain) {
        if (String.isBlank(domain)) {
            return domain;
        }
        return DOT_COM.contains(domain) ? domain + '.com' : domain;
    }
}
