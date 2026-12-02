// Reads data/release.json written by the release workflow. The download button only becomes
// active when a verified APK URL and checksum are present. Nothing here fabricates a link.
(function () {
  "use strict";
  var btn = document.getElementById("download");
  var note = document.getElementById("download-note");
  var status = document.getElementById("status");

  function fmtBytes(n) {
    if (!n) return "-";
    var mb = n / (1024 * 1024);
    return mb.toFixed(1) + " MB";
  }
  function fmtDate(iso) {
    if (!iso) return "-";
    var d = new Date(iso);
    return isNaN(d) ? "-" : d.toISOString().slice(0, 10);
  }
  function setText(id, value) {
    var el = document.getElementById(id);
    if (el) el.textContent = value;
  }

  function disable(message) {
    btn.setAttribute("aria-disabled", "true");
    btn.removeAttribute("href");
    note.textContent = message;
  }

  fetch("data/release.json", { cache: "no-store" })
    .then(function (r) {
      if (!r.ok) throw new Error("HTTP " + r.status);
      return r.json();
    })
    .then(function (rel) {
      setText("ver", rel.version || "-");
      setText("ver2", rel.version || "-");
      setText("size", fmtBytes(rel.apkSizeBytes));
      setText("updated", fmtDate(rel.lastUpdated));

      var verified = rel.status === "published" && typeof rel.apkUrl === "string" &&
        /^https:\/\//.test(rel.apkUrl) && typeof rel.apkSha256 === "string" && /^[a-f0-9]{64}$/.test(rel.apkSha256);

      if (verified) {
        btn.setAttribute("href", rel.apkUrl);
        btn.setAttribute("download", "TeenPatti-" + rel.version + ".apk");
        btn.removeAttribute("aria-disabled");
        note.textContent = "SHA-256: " + rel.apkSha256;
        status.className = "status ok";
        status.textContent = "Version " + rel.version + " is available. Checksum verified at publish time.";
      } else {
        disable("The APK is not published yet. This button activates when a verified release is available.");
        status.textContent = rel.notes || "No verified APK has been published yet.";
      }
    })
    .catch(function () {
      disable("Release information could not be loaded. Try again later.");
      status.textContent = "Release information could not be loaded.";
    });
})();
