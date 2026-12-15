/// Per-service identity.
///
/// This is the **only** file a service edits when it adopts the shared kit:
/// every other shared module reads these values. Keep them consistent with the
/// package name, the binary name, the image name, the Docker Hub repository and
/// the version tag.
library;

/// Machine-readable id, used for image name, log tags and HMAC domains.
const String serviceSlug = 'lain-ttml-api';

/// Human-facing brand line, rendered in the site header.
const String serviceTitle = 'Lain TTML';

/// One or two words describing the API, rendered under the brand.
const String serviceSubtitle = 'Lyrics API';

/// Released version, reported by `/api/v1/health`.
const String serviceVersion = '1.2.4';

/// Built-in key used when `API_KEY` and the config file leave it empty.
const String defaultApiKey = 'admin@ttml';

/// Port used when `PORT` is unset.
const int defaultPort = 8383;

/// Default upstream/base URL used when `BASE_URL` is unset, if the service
/// talks to an upstream at all. Empty otherwise.
const String defaultBaseUrl =
    'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main';
