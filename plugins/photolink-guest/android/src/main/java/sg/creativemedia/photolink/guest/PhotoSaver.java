package sg.creativemedia.photolink.guest;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.graphics.BitmapFactory;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** Fetches photos into the app's cache and saves them to Pictures/PhotoLink. */
final class PhotoSaver {
    /** The folder in Pictures that saved photos go to */
    static final String FOLDER = "PhotoLink";
    private static final int MAX_REDIRECTS = 5;
    /** Ends a photo's connection when its time is up, even in the middle of a read */
    private static final ScheduledExecutorService WATCHDOG = Executors.newSingleThreadScheduledExecutor();

    /** A photo stopped for a limit (the budget has noted it) */
    private static final class Stopped extends IOException {
        Stopped() {
            super("stopped");
        }
    }

    private PhotoSaver() {}

    /** Empties (and makes) a cache folder */
    static void clear(File folder) {
        File[] old = folder.listFiles();
        if (old != null) for (File f : old) f.delete();
        folder.mkdirs();
    }

    /**
     * One photo, fetched to `file` within the call's budget, or null (the file is then removed).
     * Redirects are followed only to PhotoLink's photo hosts (Google Drive's download goes on to
     * drive.usercontent.google.com), and only real images are kept. Bytes are counted as they arrive:
     * a photo over 40 MB, or a call over 500 MB, stops at once. A photo has 60 seconds from start to end
     * (or what's left of the call's 5 minutes).
     */
    static File fetch(String url, File file, DownloadBudget budget) {
        long started = System.currentTimeMillis();
        if (budget.stopped(started)) {
            if (budget.worst() != DownloadBudget.Limit.TOO_MUCH) budget.note(DownloadBudget.Limit.TOO_SLOW);
            return null;
        }
        DownloadBudget.PhotoCounter counter = budget.photo();
        String next = url;
        try {
            for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
                if (!PhotoFiles.allowed(next)) return null;
                long left = budget.timeLeftMillis(started, System.currentTimeMillis());
                if (left <= 0) throw tooSlow(budget);
                HttpURLConnection connection = (HttpURLConnection) new URL(next).openConnection();
                connection.setInstanceFollowRedirects(false);
                connection.setConnectTimeout((int) Math.max(1, Math.min(left, 20_000)));
                connection.setReadTimeout((int) Math.max(1, left));
                final boolean[] timedOut = { false };
                ScheduledFuture<?> watchdog = WATCHDOG.schedule(() -> {
                    timedOut[0] = true;
                    connection.disconnect();
                }, left, TimeUnit.MILLISECONDS);
                try {
                    int status = connection.getResponseCode();
                    if (status >= 300 && status < 400) {
                        String location = connection.getHeaderField("Location");
                        if (location == null) return null;
                        next = new URL(new URL(next), location).toString();
                        continue;
                    }
                    if (status < 200 || status >= 300) return null;
                    // Said to be over the cap before any of it arrives
                    if (connection.getContentLengthLong() > DownloadBudget.MAX_PHOTO_BYTES) {
                        budget.note(DownloadBudget.Limit.PHOTO_TOO_LARGE);
                        throw new Stopped();
                    }
                    try (InputStream in = connection.getInputStream(); OutputStream out = new FileOutputStream(file)) {
                        byte[] buffer = new byte[64 * 1024];
                        for (int n; (n = in.read(buffer)) > 0; ) {
                            if (counter.add(n) != null) throw new Stopped();
                            if (budget.timeLeftMillis(started, System.currentTimeMillis()) <= 0) throw tooSlow(budget);
                            out.write(buffer, 0, n);
                        }
                    }
                } catch (IOException e) {
                    if (timedOut[0] || e instanceof java.net.SocketTimeoutException) budget.note(DownloadBudget.Limit.TOO_SLOW);
                    throw e;
                } finally {
                    watchdog.cancel(false);
                    connection.disconnect();
                }
                // Only a real image (Google Drive can answer with a web page)
                BitmapFactory.Options bounds = new BitmapFactory.Options();
                bounds.inJustDecodeBounds = true;
                BitmapFactory.decodeFile(file.getPath(), bounds);
                if (bounds.outMimeType == null || bounds.outWidth <= 0) {
                    file.delete();
                    return null;
                }
                return file;
            }
        } catch (IOException | RuntimeException e) {
            file.delete();
        }
        return null;
    }

    private static Stopped tooSlow(DownloadBudget budget) {
        budget.note(DownloadBudget.Limit.TOO_SLOW);
        return new Stopped();
    }

    /** Adds a fetched photo to Pictures/PhotoLink: whether it was saved */
    static boolean toPictures(Context context, File photo) {
        BitmapFactory.Options bounds = new BitmapFactory.Options();
        bounds.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(photo.getPath(), bounds);
        String type = bounds.outMimeType == null ? "image/jpeg" : bounds.outMimeType;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContentResolver resolver = context.getContentResolver();
            ContentValues values = new ContentValues();
            values.put(MediaStore.Images.Media.DISPLAY_NAME, photo.getName());
            values.put(MediaStore.Images.Media.MIME_TYPE, type);
            values.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/" + FOLDER);
            values.put(MediaStore.Images.Media.IS_PENDING, 1);
            Uri item = resolver.insert(MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values);
            if (item == null) return false;
            try (InputStream in = new FileInputStream(photo); OutputStream out = resolver.openOutputStream(item)) {
                if (out == null) throw new IOException("No output");
                copy(in, out);
            } catch (IOException e) {
                resolver.delete(item, null, null);
                return false;
            }
            values.clear();
            values.put(MediaStore.Images.Media.IS_PENDING, 0);
            resolver.update(item, values, null, null);
            return true;
        }
        // Android 9 and older: the shared Pictures folder, then the gallery is told
        File folder = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), FOLDER);
        if (!folder.isDirectory() && !folder.mkdirs()) return false;
        File target = new File(folder, photo.getName());
        for (int n = 2; target.exists(); n++) {
            target = new File(folder, photo.getName().replaceFirst("(\\.[^.]+)$", "-" + n + "$1"));
        }
        try (InputStream in = new FileInputStream(photo); OutputStream out = new FileOutputStream(target)) {
            copy(in, out);
        } catch (IOException e) {
            target.delete();
            return false;
        }
        MediaScannerConnection.scanFile(context, new String[] { target.getPath() }, new String[] { type }, null);
        return true;
    }

    private static void copy(InputStream in, OutputStream out) throws IOException {
        byte[] buffer = new byte[64 * 1024];
        for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
    }
}
