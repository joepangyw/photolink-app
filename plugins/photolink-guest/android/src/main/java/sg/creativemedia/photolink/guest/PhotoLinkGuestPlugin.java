package sg.creativemedia.photolink.guest;

import android.app.Activity;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.android.gms.common.moduleinstall.ModuleInstall;
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest;
import com.google.mlkit.common.MlKitException;
import com.google.mlkit.vision.barcode.common.Barcode;
import com.google.mlkit.vision.codescanner.GmsBarcodeScanner;
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions;
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning;

/**
 * The bridge the website's /app page uses (src/config/guestBridge.js in the photoviewer repo):
 * scanCode, savePhotos and sharePhotos. The scanner is copied from PhotoLink Upload's camera plugin.
 */
@CapacitorPlugin(name = "PhotoLinkGuest")
public class PhotoLinkGuestPlugin extends Plugin {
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

    /** Saves photos to the phone's library ({ urls } → { saved }): comes in the next version of the app */
    @PluginMethod
    public void savePhotos(PluginCall call) {
        call.reject("Not yet");
    }

    /** The phone's share sheet with photos ({ urls }): comes in the next version of the app */
    @PluginMethod
    public void sharePhotos(PluginCall call) {
        call.reject("Not yet");
    }
}
