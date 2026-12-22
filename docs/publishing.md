# Publishing to pub.dev

Four packages are published, and each depends on the one before it, so publish
them in this order and wait for each to appear on pub.dev before the next:

1. `volley_api`
2. `volley`
3. `volley_workers`
4. `volley_workers_gen`

For each package:

```
cd packages/<name>
dart pub publish --dry-run   # must report "Package has 0 warnings"
dart pub publish
```

The first upload opens a browser to sign in with a Google account. Versions
cannot be deleted once published, only retracted or discontinued, so check the
dry run before publishing.

## Releasing a new version

`.github/workflows/publish.yml` publishes all four packages, in order, when you
push a tag such as `v0.2.0`. It runs the tests first and publishes nothing if
they fail. One tag covers every package, so they share a version number:

1. Set the same new `version` in all four `pubspec.yaml` files. Publishing a
   version that is already on pub.dev fails, and stops the packages after it.
2. Raise the sibling constraints (`volley_api: ^x.y.z`) if the new version
   needs them, and add an entry to each changelog.
3. Merge to `main`, then tag that commit and push the tag:

   ```
   git tag v0.2.0
   git push origin v0.2.0
   ```

This needs a one-time setup for each package on pub.dev: under Admin >
Automated publishing, enable GitHub Actions for `rmayobre/volley` with the tag
pattern `v{{version}}`.

The repository root and the two packages under `examples/` set
`publish_to: none` and are never published.
