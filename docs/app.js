(() => {
  const announcer = document.getElementById("copy-announcer");
  const copyButtons = document.querySelectorAll("[data-copy-target]");

  copyButtons.forEach((btn) => {
    btn.addEventListener("click", async () => {
      const targetId = btn.getAttribute("data-copy-target");
      const codeEl = targetId ? document.getElementById(targetId) : null;
      const text = codeEl?.textContent?.trim();
      if (!text) return;

      try {
        await navigator.clipboard.writeText(text);
        const labelEl = btn.querySelector(".copy-label");
        const originalText = labelEl ? labelEl.textContent : "Copy";

        btn.setAttribute("data-copied", "true");
        if (labelEl) labelEl.textContent = "Copied";
        if (announcer) {
          announcer.textContent = `Copied command: ${text}`;
        }

        window.setTimeout(() => {
          btn.removeAttribute("data-copied");
          if (labelEl) labelEl.textContent = originalText;
        }, 1800);
      } catch {
        if (announcer) {
          announcer.textContent = "Unable to copy automatically. Select the command text to copy.";
        }
      }
    });
  });

  const videoEl = document.getElementById("walkthrough-video");
  const videoToggleBtn = document.querySelector("[data-video-toggle]");
  const reducedMotionQuery = window.matchMedia("(prefers-reduced-motion: reduce)");
  let manuallyPaused = reducedMotionQuery.matches;

  const updateVideoButtonLabel = () => {
    if (!videoEl || !videoToggleBtn) return;
    videoToggleBtn.textContent = videoEl.paused ? "Play video" : "Pause video";
  };

  const syncReducedMotion = (prefersReducedMotion) => {
    if (!videoEl) return;
    if (prefersReducedMotion) {
      manuallyPaused = true;
      videoEl.removeAttribute("autoplay");
      videoEl.pause();
    } else if (!manuallyPaused) {
      videoEl.play().catch(() => {});
    }
    updateVideoButtonLabel();
  };

  if (videoEl && videoToggleBtn) {
    syncReducedMotion(reducedMotionQuery.matches);

    videoToggleBtn.addEventListener("click", () => {
      if (videoEl.paused) {
        manuallyPaused = false;
        videoEl.play().catch(() => {});
      } else {
        manuallyPaused = true;
        videoEl.pause();
      }
      updateVideoButtonLabel();
    });

    videoEl.addEventListener("play", updateVideoButtonLabel);
    videoEl.addEventListener("pause", updateVideoButtonLabel);

    reducedMotionQuery.addEventListener("change", (event) => {
      syncReducedMotion(event.matches);
    });
  }

  const showcaseRoot = document.querySelector("[data-showcase-tabs]");
  if (showcaseRoot) {
    const tabs = Array.from(showcaseRoot.querySelectorAll('[role="tab"]'));
    const panels = Array.from(showcaseRoot.querySelectorAll('[role="tabpanel"]'));

    const hasFocusableChild = (panel) =>
      Boolean(panel.querySelector('a[href], button:not([disabled]), input:not([disabled]), [tabindex]:not([tabindex="-1"])'));

    const selectTab = (nextTab, moveFocus = false) => {
      tabs.forEach((tab) => {
        const isSelected = tab === nextTab;
        tab.setAttribute("aria-selected", String(isSelected));
        tab.tabIndex = isSelected ? 0 : -1;
        tab.toggleAttribute("focusgroupstart", isSelected);
      });

      panels.forEach((panel) => {
        const isActive = panel.getAttribute("aria-labelledby") === nextTab.id;
        if (isActive) {
          panel.removeAttribute("hidden");
          if (hasFocusableChild(panel)) {
            panel.removeAttribute("tabindex");
          } else {
            panel.tabIndex = 0;
          }
          if (videoEl && panel.contains(videoEl) && !manuallyPaused && !reducedMotionQuery.matches) {
            videoEl.play().catch(() => {});
          }
        } else {
          panel.hidden = "until-found";
          panel.removeAttribute("tabindex");
          if (videoEl && panel.contains(videoEl)) {
            videoEl.pause();
          }
        }
      });

      try {
        nextTab.scrollIntoView({ block: "nearest", inline: "nearest", container: "nearest" });
      } catch {
        nextTab.scrollIntoView({ block: "nearest", inline: "nearest" });
      }

      if (moveFocus) {
        nextTab.focus({ preventScroll: true });
      }
    };

    tabs.forEach((tab, index) => {
      tab.addEventListener("click", () => selectTab(tab, false));
      tab.addEventListener("focus", () => {
        if (tab.getAttribute("aria-selected") !== "true") {
          selectTab(tab, false);
        }
      });
      tab.addEventListener("keydown", (event) => {
        let targetIndex = -1;
        if (event.key === "ArrowRight") {
          targetIndex = (index + 1) % tabs.length;
        } else if (event.key === "ArrowLeft") {
          targetIndex = (index - 1 + tabs.length) % tabs.length;
        } else if (event.key === "Home") {
          targetIndex = 0;
        } else if (event.key === "End") {
          targetIndex = tabs.length - 1;
        }
        if (targetIndex >= 0) {
          event.preventDefault();
          selectTab(tabs[targetIndex], true);
        }
      });
    });

    panels.forEach((panel) => {
      panel.addEventListener("beforematch", () => {
        const ownerId = panel.getAttribute("aria-labelledby");
        const matchingTab = tabs.find((tab) => tab.id === ownerId);
        if (matchingTab) {
          selectTab(matchingTab, false);
        }
      });
    });
  }
})();
