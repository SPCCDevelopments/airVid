# AirVid (skeleton)

Experimental AirPlay video receiver for iPhone. Advertises over Bonjour (_airplay._tcp, port 7000)
and plays video URLs handed off by the sender with AVPlayer.

Not implemented: screen mirroring, FairPlay pairing, AirPlay 2 audio.

## Build
1. Push this folder to a GitHub repo.
2. Actions tab > "Build unsigned IPA" > download the AirVid-ipa artifact.
3. Install with TrollStore / Sideloadly / SideStore.

## Test
1. Open AirVid on the iPhone (allow Local Network). Keep it in the foreground.
2. On the iPad, start a video that supports AirPlay and tap the AirPlay icon.
3. If "AirVid" appears, pick it. The log on the iPhone shows incoming requests.
4. Plug the iPhone into the monitor; the player output mirrors to it.
