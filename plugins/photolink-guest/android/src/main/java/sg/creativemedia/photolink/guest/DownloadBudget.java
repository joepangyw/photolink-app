package sg.creativemedia.photolink.guest;

/**
 * How much one save or share may fetch: 40 MB a photo and 500 MB in all, counted as the bytes arrive;
 * 60 seconds a photo, from its start to its end, and 5 minutes in all. The same as the iPhone plugin's
 * DownloadBudget.swift.
 */
final class DownloadBudget {
    /** A limit a save or share ran into, in order of what's said first */
    enum Limit {
        TOO_SLOW,
        PHOTO_TOO_LARGE,
        TOO_MUCH,
    }

    static final long MAX_PHOTO_BYTES = 40L * 1024 * 1024;
    static final long MAX_CALL_BYTES = 500L * 1024 * 1024;
    static final long MAX_PHOTO_MILLIS = 60_000L;
    static final long MAX_CALL_MILLIS = 300_000L;

    private final long started;
    private long callBytes = 0;
    private Limit worst = null;

    DownloadBudget(long startedMillis) {
        this.started = startedMillis;
    }

    /** A counter for one photo's bytes */
    PhotoCounter photo() {
        return new PhotoCounter();
    }

    /** The most serious limit reached so far */
    synchronized Limit worst() {
        return worst;
    }

    synchronized void note(Limit limit) {
        if (worst == null || worst.ordinal() < limit.ordinal()) worst = limit;
    }

    /** Milliseconds left for a photo started at photoStarted: its own minute, or what's left of the call */
    long timeLeftMillis(long photoStarted, long now) {
        return Math.min(MAX_PHOTO_MILLIS - (now - photoStarted), callTimeLeftMillis(now));
    }

    long callTimeLeftMillis(long now) {
        return MAX_CALL_MILLIS - (now - started);
    }

    /** Nothing more is fetched: the call is over its bytes or its time */
    boolean stopped(long now) {
        return worst() == Limit.TOO_MUCH || callTimeLeftMillis(now) <= 0;
    }

    /** What a save that didn't save every photo says */
    String failureMessage(int saved, int total) {
        Limit limit = worst();
        if (limit == Limit.TOO_MUCH) return "Too many photos at once.";
        if (limit == Limit.PHOTO_TOO_LARGE) return "A photo was too large to save.";
        return PhotoFiles.saveFailure(saved, total);
    }

    /** Adds bytes to the call's total: whether it's still within its cap */
    private synchronized boolean addToCall(long count) {
        if (worst == Limit.TOO_MUCH) return false;
        callBytes += count;
        if (callBytes > MAX_CALL_BYTES) {
            worst = Limit.TOO_MUCH;
            return false;
        }
        return true;
    }

    /** One photo's bytes, counted against its cap and the call's */
    final class PhotoCounter {
        private long bytes = 0;

        /** Counts bytes that arrived: null to go on, or the limit they passed */
        Limit add(long count) {
            bytes += count;
            if (bytes > MAX_PHOTO_BYTES) {
                note(Limit.PHOTO_TOO_LARGE);
                return Limit.PHOTO_TOO_LARGE;
            }
            return addToCall(count) ? null : Limit.TOO_MUCH;
        }
    }
}
