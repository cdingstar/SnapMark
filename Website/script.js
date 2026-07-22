const header = document.querySelector(".site-header");
const downloadButtons = document.querySelectorAll('a[download]');

const updateHeader = () => {
  if (!header) return;
  header.classList.toggle("is-scrolled", window.scrollY > 18);
};

window.addEventListener("scroll", updateHeader, { passive: true });
updateHeader();

downloadButtons.forEach((button) => {
  button.addEventListener("click", () => {
    button.classList.add("is-clicked");
    window.setTimeout(() => button.classList.remove("is-clicked"), 1200);
  });
});
