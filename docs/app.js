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
})();
