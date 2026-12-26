# Whichbit website

The public directory is a static site with no dependencies or analytics. Preview with `python3 -m http.server 8080 --bind 127.0.0.1 --directory public` from this folder.

Production uses an assets-only Cloudflare Worker. The maintainer runs `cf deploy ./public --dry-run` and then `cf deploy ./public` from here using a signed-in cf CLI. Forks should change the Worker name, domains, redirect, canonical URL and GitHub links before deploying.

When releasing, update the two versioned download links, release notes link and installation text. Use only the fictional notebook fixtures for images. Export the dark captures for citations, studio, Flashcards and setup as lossless WebP files without metadata.

The secondary address has a separate redirect-only Worker in the redirect folder. Run the same preview and deployment commands there if the destination changes.

From the repository root on a Retina Mac with cwebp installed, refresh the 1920 × 1080 point full-screen tour with the sample conversation.

```sh
WHICHBIT_WEBSITE=1 WHICHBIT_SNAPSHOTS="$PWD/.local/site-full" scripts/swift test --filter workspaceSnapshots
for shot in citations studio Flashcards setup; do
    cwebp -lossless -metadata none ".local/site-full/dark-$shot.png" -o "website/public/$shot.webp"
done
cp .local/site-full/dark-citations.png website/public/preview.png
```

Check the four images at 3840 × 2160 pixels and refresh the asset query versions in index.html and site.js before deploying.
