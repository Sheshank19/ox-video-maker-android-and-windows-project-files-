# OX Video Maker Android V0.2.1

Changes in this build:

- Added **Video Name** before processing. Android Save Video now opens with that MP4 name already filled in.
- New default: **After first episode**.
- Custom promo time now defaults to **00:00:00**. Existing installs are migrated once from older saved defaults.
- Promo is optional. Turn off **Include promo video** to create poster + story audio only.
- Fixed promo A/V drift caused by 0.2 FPS story sections rounding to five-second boundaries.
- **Smart promo preparation**: if the promo is already H.264 at the selected output resolution, the app preserves/copies the original video stream instead of re-encoding it. This is much faster and preserves the original promo quality.
- If a promo does need conversion, the prepared promo is cached so later videos using the same promo + quality are much faster.
- Added **1080p High Quality** and **720p Efficient**.
- Audio cards show up to three filename lines and have a dedicated info button. Tap the card/info button to see the full filename and reorder controls.
- Existing natural sorting, manual reorder, progress, Save Video and Make Another Video remain.

## Important update method

Do not paste this build on top of an older Android project folder. Extract it as a new folder and open this exact folder in Android Studio. This avoids mixed old/new source and build-cache files.

## Run on your phone

Connect the Android phone with USB debugging enabled, then run:

```bat
CLEAN_AND_RUN_ON_PHONE.bat
```

Or from the project terminal:

```powershell
flutter pub get
flutter run -d YOUR_DEVICE_ID
```
