"use strict";

// Each WebView resolves the same app preference, without changing Windows.
// The DOM holds final values, so cancelling an effect always settles the UI.
function createMotionController(onChange) {
  const system = window.matchMedia("(prefers-reduced-motion: reduce)");
  const effects = new Map();
  let mode, enabled = false;

  function apply() {
    enabled = mode === "smooth" || (mode === "auto" && !system.matches);
    document.documentElement.dataset.motion = enabled ? "smooth" : "reduced";
    if (!enabled) {
      for (const effect of effects.values()) effect.cancel();
      effects.clear();
    }
    onChange?.(mode, enabled);
  }

  system.addEventListener("change", () => {
    if (mode === "auto") apply();
  });

  return {
    get enabled() { return enabled; },
    setMode(value) {
      const next = value === "smooth" || value === "reduced" ? value : "auto";
      if (mode === next) return;
      mode = next;
      apply();
    },
    cancel(el) {
      effects.get(el)?.cancel();
      effects.delete(el);
    },
    from(el, frame, duration, delay = 0) {
      if (!enabled) return;
      this.cancel(el);
      const effect = el.animate([frame, {}], {
        duration, delay, fill: "backwards", easing: "cubic-bezier(.2,.82,.24,1)",
      });
      effects.set(el, effect);
      effect.onfinish = effect.oncancel = () => {
        if (effects.get(el) === effect) effects.delete(el);
      };
    },
  };
}
