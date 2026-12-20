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

/** Fetches photos into the app's cache and saves them to Pictures/PhotoLink. */
final class PhotoSaver {
    /** The folder in Pictures that saved photos go to */
    static final String FOLDER = "PhotoLink";
    private static final int MAX_REDIRECTS = 5;

    private PhotoSaver() {}

    /** Empties (and makes) a cache folder */
    static void clear(File folder) {
        File[] old = folder.listFiles();
        if (old != null) for (File f : old) f.delete();
        folder.mkdirs();
    }

    /**
     * One photo, fetched to `file`, or null. Redirects are followed only to PhotoLink's photo hosts
     * (Google Drive's download goes on to drive.usercontent.google.com), and only real images are kept.
     */
    static File fetch(String url, File file) {
        String next = url;
        try {
            for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
                if (!PhotoFiles.allowed(next)) return null;
                HttpURLConnection connection = (HttpURLConnection) new URL(next).openConnection();
                connection.setInstanceFollowRedirects(false);
                connection.setConnectTimeout(20000);
                connection.setReadTimeout(60000);
                try {
                    int status = connection.getResponseCode();
                    if (status >= 300 && status < 400) {
                        String location = connection.getHeaderField("Location");
                        if (location == null) return null;
                        next = new URL(new URL(next), location).toString();
                        continue;
                    }
                    if (status < 200 || status >= 300) return null;
                    try (InputStream in = connection.getInputStream(); OutputStream out = new FileOutputStream(file)) {
                        copy(in, out);
                    }
                } finally {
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
