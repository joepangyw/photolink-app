package sg.creativemedia.photolink.guest;

import androidx.core.content.FileProvider;

/**
 * Hands shared photos (in the app's cache) to the app the guest shares with. Its own class, so its
 * manifest entry doesn't clash with the app's own FileProvider.
 */
public class ShareFileProvider extends FileProvider {}
