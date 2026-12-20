package sg.creativemedia.photolink.guest;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.TimeZone;
import org.junit.Test;

public class PhotoFilesTest {
    private static final TimeZone SINGAPORE = TimeZone.getTimeZone("Asia/Singapore");

    private static String refusal(List<String> urls) {
        try {
            PhotoFiles.checked(urls);
        } catch (PhotoFiles.Refused e) {
            return e.getMessage();
        }
        fail("expected a refusal");
        return null;
    }

    @Test
    public void onlyHttpsAddressesAreFetchedAtMost50() throws Exception {
        // Where the download page's photos are: PhotoLink's storage, the older Firebase copies, the
        // site itself, and Google Drive (photos with no frame)
        assertTrue(PhotoFiles.allowed("https://media.creativemedia.sg/d/acme/AbC123/0.jpg"));
        assertTrue(PhotoFiles.allowed("https://photolink.creativemedia.sg/samples/1.jpg"));
        assertTrue(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/o/a%2Fb.jpg?alt=media"));
        assertTrue(PhotoFiles.allowed("https://drive.google.com/uc?export=download&id=abc"));
        assertTrue(PhotoFiles.allowed("https://drive.usercontent.google.com/download?id=abc&export=download"));
        assertTrue(PhotoFiles.allowed("HTTPS://Media.CreativeMedia.sg/d/acme/x/1.jpg"));

        // Anything else is refused
        assertFalse(PhotoFiles.allowed("http://media.creativemedia.sg/d/acme/x/0.jpg"));
        assertFalse(PhotoFiles.allowed("https://example.com/photo.jpg"));
        assertFalse(PhotoFiles.allowed("https://media.creativemedia.sg.example.com/0.jpg"));
        assertFalse(PhotoFiles.allowed("https://evil.media.creativemedia.sg/0.jpg"));
        assertFalse(PhotoFiles.allowed("https://someone@media.creativemedia.sg/0.jpg"));
        assertFalse(PhotoFiles.allowed("https://media.creativemedia.sg:8443/0.jpg"));
        assertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/another-bucket/o/a.jpg?alt=media"));
        assertFalse(PhotoFiles.allowed("https://drive.google.com/file/d/abc/view"));
        // The Firebase bucket is a whole path segment, Drive's download is /uc exactly
        assertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app.evil/o/a.jpg"));
        assertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.appx/o/a.jpg"));
        assertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/o/%2e%2e/x"));
        assertFalse(PhotoFiles.allowed("https://drive.google.com/ucx"));
        assertFalse(PhotoFiles.allowed("https://drive.google.com/uc/x"));
        assertFalse(PhotoFiles.allowed("https://usercontent.google.com/download?id=abc"));
        assertFalse(PhotoFiles.allowed("https://firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/../another-bucket/o/a.jpg"));
        assertFalse(PhotoFiles.allowed("file:///etc/hosts"));
        assertFalse(PhotoFiles.allowed("data:image/jpeg;base64,AAAA"));
        assertFalse(PhotoFiles.allowed(""));
        assertFalse(PhotoFiles.allowed(null));

        // A call takes at most 50, every one allowed
        String photo = "https://media.creativemedia.sg/d/acme/x/0.jpg";
        assertEquals(0, PhotoFiles.checked(new ArrayList<>()).size());
        assertEquals(50, PhotoFiles.checked(Collections.nCopies(50, photo)).size());
        assertEquals("Choose up to 50 photos at a time.", refusal(Collections.nCopies(51, photo)));
        assertEquals("These photos can't be saved from here.", refusal(Arrays.asList(photo, "https://example.com/photo.jpg")));
    }

    @Test
    public void savedPhotosAreNamedPhotoLinkDateNumber() {
        // 20 Dec 2026, 10:00 in Singapore
        Date morning = new Date(1_797_732_000_000L);
        assertEquals("PhotoLink-20261220-01.jpg", PhotoFiles.fileName(0, 5, morning, SINGAPORE));
        assertEquals("PhotoLink-20261220-10.jpg", PhotoFiles.fileName(9, 12, morning, SINGAPORE));
        assertEquals("PhotoLink-20261220-50.jpg", PhotoFiles.fileName(49, 50, morning, SINGAPORE));
        // The phone's own date: 17:00 UTC on the 20th is already the 21st in Singapore
        Date lateUtc = new Date(1_797_786_000_000L);
        assertEquals("PhotoLink-20261221-01.jpg", PhotoFiles.fileName(0, 1, lateUtc, SINGAPORE));
        assertEquals("PhotoLink-20261220-01.jpg", PhotoFiles.fileName(0, 1, lateUtc, TimeZone.getTimeZone("UTC")));
    }

    @Test
    public void aFailedSaveSaysHowManyWereSaved() {
        assertEquals("Saved 3 of 5 photos. Try again for the rest.", PhotoFiles.saveFailure(3, 5));
        assertEquals("Saved 1 of 2 photos. Try again for the rest.", PhotoFiles.saveFailure(1, 2));
        assertEquals("Couldn't save the photos. Check you're online and try again.", PhotoFiles.saveFailure(0, 4));
        assertEquals("Couldn't save the photo. Check you're online and try again.", PhotoFiles.saveFailure(0, 1));
        assertEquals("Photos access is off. Turn it on in Settings → PhotoLink.", PhotoFiles.PHOTOS_DENIED);
    }
}
