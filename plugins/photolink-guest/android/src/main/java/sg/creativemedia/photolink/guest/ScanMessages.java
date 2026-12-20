package sg.creativemedia.photolink.guest;

/** What the receipt scanner tells the guest, kept apart from Google's scanner so it can be tested. */
final class ScanMessages {
    /** No ML Kit error code (the failure wasn't one of ML Kit's) */
    static final int UNKNOWN = -1;
    /** ML Kit's MlKitException.UNAVAILABLE: Google's scanner hasn't finished downloading */
    private static final int UNAVAILABLE = 14;

    private ScanMessages() {}

    static String forFailure(int mlKitCode) {
        if (mlKitCode == UNAVAILABLE) {
            return "The scanner is still downloading on this phone. Try again in a minute, or type your photo pass number.";
        }
        return "Couldn't scan the QR. Type your photo pass number instead.";
    }

    /** The QR's text, or null when it read as blank */
    static String valueOf(String raw) {
        if (raw == null) return null;
        String value = raw.trim();
        return value.isEmpty() ? null : value;
    }
}
