package sg.creativemedia.photolink.guest;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.junit.Test;

public class ScanMessagesTest {
    @Test
    public void aScannerStillDownloadingSaysSoAndOffersThePassNumber() {
        // ML Kit's UNAVAILABLE (14): Google's scanner hasn't finished downloading on this phone
        assertEquals(
            "The scanner is still downloading on this phone. Try again in a minute, or type your photo pass number.",
            ScanMessages.forFailure(14)
        );
    }

    @Test
    public void anyOtherFailureIsPlainAndOffersThePassNumber() {
        assertEquals("Couldn't scan the QR. Type your photo pass number instead.", ScanMessages.forFailure(13));
        assertEquals("Couldn't scan the QR. Type your photo pass number instead.", ScanMessages.forFailure(ScanMessages.UNKNOWN));
    }

    @Test
    public void aBlankReadIsNotAReceipt() {
        assertNull(ScanMessages.valueOf(null));
        assertNull(ScanMessages.valueOf("   "));
        assertEquals("https://photolink.creativemedia.sg/d/abcdefghijklmnopqrstuvwx", ScanMessages.valueOf(" https://photolink.creativemedia.sg/d/abcdefghijklmnopqrstuvwx "));
    }
}
