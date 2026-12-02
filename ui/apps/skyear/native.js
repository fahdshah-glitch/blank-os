/* Blank OS stand-in for SkyEar's Android "Native" bridge.
   The Android wrapper gave the page five abilities; on Blank the laptop provides them:
     fetch       -> the brain reads flight data from SkyEar's own sites (and nothing else)
     fetchB64    -> map tiles under the planes (satellite + night lights) and runways (OpenStreetMap)
     getLocation -> your home city from Blank's setup
     synth       -> Blank's voice speaks the board announcements (English)
     openAtc     -> opens LiveATC's own page for the airport; press play there
     immersive   -> browser full screen
   Esc acts like Android's back button. */
(function () {
  const post = (path, body) =>
    fetch(path, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(body || {})})
      .then(r => r.text());
  const reply = (id, txt) => { try { if (window.__nb) window.__nb(id, txt); } catch (e) {} };
  const run = (id, p) => p.then(t => reply(id, t)).catch(e => reply(id, JSON.stringify({error: String(e)})));
  let atcWin = null;
  window.Native = {
    fetch(id, url, method, body) { run(id, post("/native/fetch", {url, method, body})); },
    // map tiles (satellite + night lights) as base64 images, like the Android bridge
    fetchB64(id, url) { run(id, post("/native/fetchb64", {url})); },
    getLocation(id) { run(id, post("/native/location", {})); },
    synth(id, text, lang) { run(id, post("/native/synth", {text, lang})); },
    immersive(on) {
      try {
        if (on && !document.fullscreenElement) document.documentElement.requestFullscreen().catch(() => {});
        if (!on && document.fullscreenElement) document.exitFullscreen().catch(() => {});
      } catch (e) {}
    },
    openAtc(list, mode) {
      const icao = String(list || "").split(",")[0] || "CYYZ";
      const url = "https://www.liveatc.net/search/?icao=" + encodeURIComponent(icao);
      try {
        if (atcWin && !atcWin.closed) atcWin.location.href = url;
        else atcWin = window.open(url, "skyear-atc", "width=560,height=760");
      } catch (e) {}
      setTimeout(() => { if (window.__atcSt) window.__atcSt("LiveATC " + icao + " opened in a window - press play there"); }, 300);
    },
    stopAtcPanel() { try { if (atcWin) atcWin.close(); } catch (e) {} atcWin = null; }
  };
  addEventListener("keydown", e => { if (e.key === "Escape" && window.__back) window.__back(); });
})();
