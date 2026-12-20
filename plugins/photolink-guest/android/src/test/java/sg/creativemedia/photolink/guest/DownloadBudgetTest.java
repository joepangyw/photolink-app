package sg.creativemedia.photolink.guest;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class DownloadBudgetTest {
    private static final long MB = 1024L * 1024L;
    private static final long T0 = 1_797_732_000_000L;

    @Test
    public void aPhotoStopsAt40MBAndACallAt500MB() {
        DownloadBudget one = new DownloadBudget(T0);
        DownloadBudget.PhotoCounter photo = one.photo();
        assertNull(photo.add(40 * MB));
        assertEquals(DownloadBudget.Limit.PHOTO_TOO_LARGE, photo.add(1));
        assertEquals(DownloadBudget.Limit.PHOTO_TOO_LARGE, one.worst());

        // 12 photos of 40 MB, then 20 MB more is exactly 500 MB; one byte more is too much, for any photo
        DownloadBudget call = new DownloadBudget(T0);
        for (int i = 0; i < 12; i++) assertNull(call.photo().add(40 * MB));
        DownloadBudget.PhotoCounter thirteenth = call.photo();
        assertNull(thirteenth.add(20 * MB));
        assertNull(call.worst());
        assertEquals(DownloadBudget.Limit.TOO_MUCH, thirteenth.add(1));
        assertEquals(DownloadBudget.Limit.TOO_MUCH, call.photo().add(1));
        assertEquals(DownloadBudget.Limit.TOO_MUCH, call.worst());
        assertTrue(call.stopped(T0));
    }

    @Test
    public void aPhotoHas60SecondsAndACall5Minutes() {
        DownloadBudget budget = new DownloadBudget(T0);
        // A photo's own minute, from its start to its end (not between reads)
        assertEquals(50_000L, budget.timeLeftMillis(T0, T0 + 10_000));
        // Near the end of the call, the call's 5 minutes are what's left
        assertEquals(40_000L, budget.timeLeftMillis(T0 + 250_000, T0 + 260_000));
        assertEquals(180_000L, budget.callTimeLeftMillis(T0 + 120_000));
        assertFalse(budget.stopped(T0 + 299_000));
        assertTrue(budget.stopped(T0 + 300_000));
        assertTrue(budget.timeLeftMillis(T0 + 299_000, T0 + 301_000) <= 0);
    }

    @Test
    public void whatALimitSays() {
        DownloadBudget none = new DownloadBudget(T0);
        assertEquals("Saved 2 of 3 photos. Try again for the rest.", none.failureMessage(2, 3));
        DownloadBudget slow = new DownloadBudget(T0);
        slow.note(DownloadBudget.Limit.TOO_SLOW);
        assertEquals("Saved 1 of 4 photos. Try again for the rest.", slow.failureMessage(1, 4));
        slow.note(DownloadBudget.Limit.PHOTO_TOO_LARGE);
        assertEquals("A photo was too large to save.", slow.failureMessage(1, 4));
        slow.note(DownloadBudget.Limit.TOO_MUCH);
        slow.note(DownloadBudget.Limit.TOO_SLOW);
        assertEquals(DownloadBudget.Limit.TOO_MUCH, slow.worst());
        assertEquals("Too many photos at once.", slow.failureMessage(1, 4));
    }
}
