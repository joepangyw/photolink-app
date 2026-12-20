package sg.creativemedia.photolink.guest;

import android.Manifest;
import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import com.google.android.gms.common.moduleinstall.ModuleInstall;
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest;
import com.google.mlkit.common.MlKitException;
import com.google.mlkit.vision.barcode.common.Barcode;
import com.google.mlkit.vision.codescanner.GmsBarcodeScanner;
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions;
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning;
import java.io.File;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.TimeZone;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * The bridge the website's /app page uses (src/config/guestBridge.js in the photoviewer repo):
 * scanCode, savePhotos and sharePhotos. The scanner is copied from PhotoLink Upload's camera plugin.
 * Photos are fetched only from PhotoLink's photo hosts (PhotoFiles).
 */
@CapacitorPlugin(
    name = "PhotoLinkGuest",
    permissions = {
        // Android 9 and older only: saving to Pictures/PhotoLink (newer phones need no permission)
        @Permission(alias = "storage", strings = { Manifest.permission.WRITE_EXTERNAL_STORAGE }),
    }
)
public class PhotoLinkGuestPlugin extends Plugin {
    /** Fetching and saving happen off the main thread, one call at a time */
    private final ExecutorService work = Executors.newSingleThreadExecutor();
    @Override
    public void load() {
        // Google downloads its code scanner the first time it's needed: start that now, so the
        // guest's first scan doesn't fail while it downloads
        try {
            ModuleInstall.getClient(getContext())
                .installModules(ModuleInstallRequest.newBuilder().addApi(GmsBarcodeScanning.getClient(getContext())).build());
        } catch (RuntimeException e) {
            // No Google Play services (some phones): scanning says so, and the pass number can be typed
        }
        // Photos from the last share (Android doesn't say when sharing is done)
        work.execute(() -> PhotoSaver.clear(new File(getContext().getCacheDir(), "PhotoLinkShare")));
    }

    /**
     * Reads a QR code with the phone's camera (the guest's receipt), using Google's code scanner:
     * it brings its own camera screen and needs no camera permission. Resolves { value }, rejects
     * "Cancelled" if the guest closes it.
     */
    @PluginMethod
    public void scanCode(PluginCall call) {
        Activity activity = getActivity();
        if (activity == null) {
            call.reject("Couldn't open the camera.");
            return;
        }
        GmsBarcodeScannerOptions options = new GmsBarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .enableAutoZoom()
            .build();
        GmsBarcodeScanner scanner = GmsBarcodeScanning.getClient(activity, options);
        scanner
            .startScan()
            .addOnSuccessListener(barcode -> {
                String value = ScanMessages.valueOf(barcode.getRawValue());
                if (value == null) {
                    call.reject("That QR couldn't be read. Try again, or type your photo pass number.");
                    return;
                }
                JSObject result = new JSObject();
                result.put("value", value);
                call.resolve(result);
            })
            .addOnCanceledListener(() -> call.reject("Cancelled"))
            .addOnFailureListener(e -> call.reject(ScanMessages.forFailure(e instanceof MlKitException ? ((MlKitException) e).getErrorCode() : ScanMessages.UNKNOWN)));
    }

    /**
     * The checked addresses of a save or share (a list of strings, at most 50, every one on PhotoLink's
     * photo hosts), or null after rejecting the call
     */
    private static List<String> urlsOf(PluginCall call) {
        JSArray given = call.getArray("urls");
        if (given == null) {
            call.reject("These photos can't be saved from here.");
            return null;
        }
        List<String> urls = new ArrayList<>();
        for (int i = 0; i < given.length(); i++) {
            Object item = given.opt(i);
            if (!(item instanceof String)) {
                call.reject("These photos can't be saved from here.");
                return null;
            }
            urls.add((String) item);
        }
        try {
            return PhotoFiles.checked(urls);
        } catch (PhotoFiles.Refused e) {
            call.reject(e.getMessage());
            return null;
        }
    }

    /**
     * Saves photos to Pictures/PhotoLink ({ urls } → { saved }). Rejects PhotoFiles.PHOTOS_DENIED (code
     * PHOTOS_DENIED) when storage access is refused (Android 9 and older). When some couldn't be saved
     * (fetch failed, or a size or time limit was reached), the ones fetched are still saved and it
     * rejects with what happened (code SAVE_FAILED, data { saved, total }).
     */
    @PluginMethod
    public void savePhotos(PluginCall call) {
        // The addresses are checked before any permission is asked for
        if (urlsOf(call) == null) return;
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && getPermissionState("storage") != PermissionState.GRANTED) {
            requestPermissionForAlias("storage", call, "storageAnswered");
            return;
        }
        save(call);
    }

    @PermissionCallback
    private void storageAnswered(PluginCall call) {
        if (getPermissionState("storage") != PermissionState.GRANTED) {
            call.reject(PhotoFiles.PHOTOS_DENIED, "PHOTOS_DENIED");
            return;
        }
        save(call);
    }

    private void save(PluginCall call) {
        List<String> urls = urlsOf(call);
        if (urls == null) return;
        work.execute(() -> {
            File folder = new File(getContext().getCacheDir(), "PhotoLinkSave");
            PhotoSaver.clear(folder);
            Date now = new Date();
            DownloadBudget budget = new DownloadBudget(System.currentTimeMillis());
            int saved = 0;
            for (int i = 0; i < urls.size(); i++) {
                File file = PhotoSaver.fetch(urls.get(i), new File(folder, PhotoFiles.fileName(i, urls.size(), now, TimeZone.getDefault())), budget);
                if (file != null && PhotoSaver.toPictures(getContext(), file)) saved++;
                if (file != null) file.delete();
            }
            PhotoSaver.clear(folder);
            if (saved == urls.size()) {
                JSObject result = new JSObject();
                result.put("saved", saved);
                call.resolve(result);
            } else {
                JSObject data = new JSObject();
                data.put("saved", saved);
                data.put("total", urls.size());
                call.reject(budget.failureMessage(saved, urls.size()), "SAVE_FAILED", data);
            }
        });
    }

    /**
     * The phone's share sheet with the photos ({ urls }), fetched to the app's cache first (within the
     * same limits as saving). Shares the photos that could be fetched. The files stay until the next
     * share or the next start of the app.
     */
    @PluginMethod
    public void sharePhotos(PluginCall call) {
        List<String> urls = urlsOf(call);
        if (urls == null) return;
        if (urls.isEmpty()) {
            call.resolve();
            return;
        }
        work.execute(() -> {
            // Only the latest share's photos are kept
            File folder = new File(getContext().getCacheDir(), "PhotoLinkShare");
            PhotoSaver.clear(folder);
            Date now = new Date();
            DownloadBudget budget = new DownloadBudget(System.currentTimeMillis());
            ArrayList<Uri> uris = new ArrayList<>();
            for (int i = 0; i < urls.size(); i++) {
                File file = PhotoSaver.fetch(urls.get(i), new File(folder, PhotoFiles.fileName(i, urls.size(), now, TimeZone.getDefault())), budget);
                if (file != null) uris.add(FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".photolink.share", file));
            }
            Activity activity = getActivity();
            if (uris.isEmpty() || activity == null) {
                String nothing = budget.worst() == null ? "Couldn't get the photos. Check you're online and try again." : budget.failureMessage(0, urls.size());
                call.reject(uris.isEmpty() ? nothing : "Couldn't open sharing.");
                return;
            }
            Intent send = new Intent(Intent.ACTION_SEND_MULTIPLE);
            send.setType("image/jpeg");
            send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris);
            ClipData clip = ClipData.newRawUri("", uris.get(0));
            for (int i = 1; i < uris.size(); i++) clip.addItem(new ClipData.Item(uris.get(i)));
            send.setClipData(clip);
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            activity.runOnUiThread(() -> {
                activity.startActivity(Intent.createChooser(send, null));
                call.resolve();
            });
        });
    }
}
