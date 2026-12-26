const retrineMaxURLBytes = 4096;
const retrineEncoder = new TextEncoder();

function retrineMatch(href) {
  if (typeof href !== "string" || !href || href.length > retrineMaxURLBytes ||
      /[\s\x00-\x1f\x7f-\x9f\\]/.test(href) || retrineEncoder.encode(href).length > retrineMaxURLBytes) return null;

  // Match the raw authority and path: URL parsing would normalize dot segments before validation.
  const parts = /^https:\/\/(open\.spotify\.com|spotify\.link|spotify\.app\.link)(?::443)?(\/[^?#]*)(\?[^#]*)?(?:#.*)?$/i.exec(href);
  if (!parts) return null;
  const host = parts[1].toLowerCase();
  let path = parts[2];
  let autoOpen = false;
  if (host === "open.spotify.com") {
    if (path.includes("//")) return null;
    if (path.endsWith("/")) path = path.slice(0, -1);
    let segments;
    try {
      segments = path.slice(1).split("/").map(decodeURIComponent);
    } catch {
      return null;
    }
    if (/^intl-[A-Za-z]{2}(?:-[A-Za-z]{2})?$/.test(segments[0])) segments.shift();
    const embed = segments[0] === "embed";
    if (embed) segments.shift();
    const query = new URLSearchParams(parts[3]);
    // A playlist invitation needs the web page; the app opens public items only.
    if (query.has("pt")) return null;
    if (segments.length === 4 && segments[0] === "user" && segments[2] === "playlist" && !embed) {
      if (!retrineUserID(segments[1])) return null;
      segments.splice(0, 2);
    }
    if (segments.length !== 2) return null;
    const [root, id] = segments;
    if (root === "user") {
      if (!retrineUserID(id)) return null;
    } else {
      if (!/^[A-Za-z0-9]{22}$/.test(id)) return null;
      if (root === "socialsession") {
        if (embed) return null;
      } else {
        if (!/^(track|album|artist|playlist|show|episode)$/.test(root)) return null;
        autoOpen = !embed;
      }
    }
    path = `/${root}/${id}`;
    const seconds = query.get("t");
    if (root === "episode" && /^[0-9]+$/.test(seconds)) path += `?t=${seconds}`;
  } else {
    if (!/^\/[A-Za-z0-9_-]+$/.test(path)) return null;
    path += parts[3] || "";
  }
  const destination = `retrine://${host}${path}`;
  return retrineEncoder.encode(destination).length <= retrineMaxURLBytes ? { destination, autoOpen } : null;
}

function retrineUserID(id) {
  return /^[A-Za-z0-9._~-]{1,255}$/.test(id) && id !== "." && id !== "..";
}

function retrineDestination(href) {
  return retrineMatch(href)?.destination ?? null;
}

if (typeof module !== "undefined") {
  module.exports = retrineDestination;
  module.exports.retrineMatch = retrineMatch;
}
