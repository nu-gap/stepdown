# StepDown

StepDown is a small GNUstep/Cocoa Markdown viewer and creator written in
Objective-C using Objective-C 1.0 style. It provides a split editor/preview
windows, file open/save/save-as, and live Markdown rendering without WebKit.

This app is meant to be small and simple.  It renders a subset of the
markdown standard.  I will try to get it as close to 100% as possible without
using WebKit (or the libs-webkitcef).

## Future Plans

- Add support for more of the MD standard.
- Better support for code blocks.

## Features

- Create, edit, open, and save multiple Markdown files at once.
- Live rendered preview using `NSAttributedString`.
- Print rendered Markdown with File → Print (Cmd+P on macOS), using the native
  print dialog and automatic pagination, including unsaved edits.
- Text wraps to each pane, with synchronized scroll progress in both directions.
- Basic Markdown support: headings, bullets, numbered lists, block quotes,
  code blocks, horizontal rules, links, inline code, bold, and italic text.
- Click inline or reference-style Markdown links in the preview to open them
  in the default application. Reference definitions are hidden from the preview.
  Relative file links resolve from the document’s folder. Links in tables are
  still rendered as static text because tables use image attachments.
- Inline and reference-style Markdown images, plus HTML `<img>` tags.
  Local images resolve relative to the document. Remote HTTP/HTTPS images load
  in the background and refresh the preview when ready.
- Programmatic AppKit UI, with no nib or storyboard dependency.
- Manual retain/release memory management.

## Browser preference (Linux)

Web links use the Linux desktop's default browser through `xdg-open` by default.
Use **Preferences → Use Linux Default Browser** to switch this off and use
GNUstep's registered handler instead. The setting is saved between launches.
If `xdg-open` is unavailable or fails, StepDown falls back to GNUstep. Opening
links does not block the editor while the browser runs. File and mail links
continue to use the workspace's registered applications.

## Screenshots

On macOS:
<img width="1169" height="808" alt="md-demo-mac" src="https://github.com/user-attachments/assets/518ec7d0-9d56-47e7-af10-21d39e710a92" />

On GNUstep:
<img width="1239" height="833" alt="md-demo-gs" src="https://github.com/user-attachments/assets/0ddd51c4-8172-44ee-aa9b-7cb050f7e364" />

## Generative AI disclosure

This app was created partly with Generative AI.

## Build On GNUstep/Linux

Install GNUstep development packages and libcurl development headers
(for example, `libcurl4-openssl-dev` on Debian/Ubuntu), then run:

```sh
make
```

If your distribution uses GNUstep Make, this also works:

```sh
make -f GNUmakefile
```

Run:

```sh
./obj/StepDown
```

or, with GNUstep Make:

```sh
openapp ./StepDown.app
```

## Build On macOS

Run:

```sh
make
```

Run:

```sh
open build/StepDown.app
```

## Notes

The renderer is intentionally native and conservative rather than a complete
CommonMark implementation. This keeps the application portable across Cocoa and
GNUstep without requiring WebKit or external Markdown libraries.

## Layout regression checks (GNUstep/Linux)

With GNUstep development packages and `xvfb-run` installed, run:

```sh
tests/run-layout-tests.sh
```

This checks link destinations, browser routing and fallback, the preference
menu, wrapping, window and divider resizing, scrolling from either pane,
preview refreshes, and short documents on an isolated display.

## Image loading

Both platforms use libcurl for remote images, with certificate verification,
HTTP redirects (up to 10), a 10-second connection timeout, and a 30-second
transfer timeout. Downloads are limited to four concurrent requests and 32 MiB
per image. macOS links the system libcurl; Linux needs its development package.
Image decoding and text attachment updates run on the main thread.

While loading, or after a failure, the preview shows the image's alt text.
Failures are logged to the console. Successful images are cached for the app
session; failed requests may retry on a subsequent preview refresh after
30 seconds. Printing uses images already loaded: wait for the preview images
to appear before printing. Supported image formats depend on the platform's
`NSImage` decoders; PNG and JPEG are recommended for portable documents.

Run the image regression checks with GNUstep, Python 3, and `xvfb-run`:

```sh
tests/run-image-tests.sh
```

These use a local HTTP server to check redirects, background loading, cache
reuse, automatic preview refresh, HTTP failures, invalid image data, local
images, Markdown image syntax, and attachment dimensions.
