package sg.creativemedia.photolink.guest;

import java.net.URI;
import java.net.URISyntaxException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Calendar;
import java.util.Date;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TimeZone;

/**
 * Which photo addresses the app fetches, the names saved photos get, and what a failed save says.
 * The same as the iPhone plugin's PhotoFiles.swift.
 */
final class PhotoFiles {
    /** The most photos one save or share takes */
    static final int MAX_PER_CALL = 50;

    /**
     * Where the download page's photos are (the website's framed-photo function): PhotoLink's photo
     * storage, the site itself (sample photos), and Google Drive (photos with no frame; Drive answers
     * drive.google.com/uc by sending the file from drive.usercontent.google.com)
     */
    private static final Set<String> HOSTS = new HashSet<>(Arrays.asList(
        "media.creativemedia.sg",
        "photolink.creativemedia.sg",
        "drive.usercontent.google.com"
    ));
    /** The older Firebase copies: only PhotoLink's own bucket */
    private static final String FIREBASE_HOST = "firebasestorage.googleapis.com";
    private static final String FIREBASE_PATH = "/v0/b/photo-viewer-5eccb.firebasestorage.app/";
    /** Google Drive's download address (not its pages) */
    private static final String DRIVE_HOST = "drive.google.com";
    private static final String DRIVE_PATH = "/uc";

    static final String PHOTOS_DENIED = "Photos access is off. Turn it on in Settings → PhotoLink.";

    /** A save or share the app won't do, with what to tell the guest */
    static final class Refused extends Exception {
        Refused(String message) {
            super(message);
        }
    }

    private PhotoFiles() {}

    /** An https address on one of PhotoLink's photo hosts (no other port, no user name) */
    static boolean allowed(String text) {
        if (text == null || text.isEmpty()) return false;
        URI uri;
        try {
            uri = new URI(text);
        } catch (URISyntaxException e) {
            return false;
        }
        if (!"https".equalsIgnoreCase(uri.getScheme()) || uri.getRawUserInfo() != null || uri.getPort() != -1 || uri.getHost() == null) return false;
        String path = uri.getPath() == null ? "" : uri.getPath();
        // No stepping out of a folder ("..")
        for (String segment : path.split("/")) {
            if (segment.equals("..") || segment.equals(".")) return false;
        }
        String host = uri.getHost().toLowerCase(Locale.ROOT);
        if (HOSTS.contains(host)) return true;
        String rawPath = uri.getRawPath() == null ? "" : uri.getRawPath();
        if (host.equals(FIREBASE_HOST)) return rawPath.startsWith(FIREBASE_PATH);
        if (host.equals(DRIVE_HOST)) return rawPath.equals(DRIVE_PATH);
        return false;
    }

    /** The addresses of one save or share: at most 50, every one allowed */
    static List<String> checked(List<String> urls) throws Refused {
        if (urls.size() > MAX_PER_CALL) throw new Refused("Choose up to " + MAX_PER_CALL + " photos at a time.");
        List<String> out = new ArrayList<>();
        for (String url : urls) {
            if (!allowed(url)) throw new Refused("These photos can't be saved from here.");
            out.add(url);
        }
        return out;
    }

    /** A saved photo's name: PhotoLink-<the phone's date>-<its place from 01>.jpg */
    static String fileName(int index, int count, Date date, TimeZone timeZone) {
        Calendar day = Calendar.getInstance(timeZone, Locale.ROOT);
        day.setTime(date);
        int digits = Math.max(2, String.valueOf(count).length());
        return String.format(Locale.ROOT, "PhotoLink-%04d%02d%02d-%0" + digits + "d.jpg",
            day.get(Calendar.YEAR), day.get(Calendar.MONTH) + 1, day.get(Calendar.DAY_OF_MONTH), index + 1);
    }

    /** What a save that didn't save every photo says */
    static String saveFailure(int saved, int total) {
        if (saved > 0) return "Saved " + saved + " of " + total + " photos. Try again for the rest.";
        return total == 1
            ? "Couldn't save the photo. Check you're online and try again."
            : "Couldn't save the photos. Check you're online and try again.";
    }
}
