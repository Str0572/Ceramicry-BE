//= require active_admin/base
//= require activeadmin_addons/all
//= require chartkick
//= require Chart.bundle

(function () {
  function sidebar() {
    return document.querySelector("#sidebar");
  }

  function sidebarToggle(event) {
    var sb = sidebar();
    var insideSection = document.querySelector("#filters_sidebar_section");
    if (!sb) return;

    var insideFilter = insideSection && (event.target === insideSection || insideSection.contains(event.target));
    if (!insideFilter && event.target.className !== "select2-selection__choice__remove") {
      sb.classList.toggle("sidebar_open");
    }
  }

  function menuButton() {
    return document.querySelector("#utility_nav");
  }

  function menu() {
    return document.querySelector("#tabs");
  }

  function menuToggle(event) {
    var m = menu();
    if (!m) return;

    var currentUser = document.querySelector("#current_user");
    var logout = document.querySelector("#logout");
    var forbiddenLinks =
      (logout && (event.target === logout || logout.contains(event.target))) ||
      (currentUser && (event.target === currentUser || currentUser.contains(event.target)));

    if (!forbiddenLinks) {
      m.classList.toggle("tabs_open");
    }
  }

  function menuClose(event) {
    var m = menu();
    var btn = menuButton();
    if (!m) return;

    var forbiddenLinks =
      event.target === m ||
      m.contains(event.target) ||
      (btn && (event.target === btn || btn.contains(event.target)));

    if (m.classList.contains("tabs_open") && !forbiddenLinks) {
      m.classList.remove("tabs_open");
    }
  }

  function onNestedClick(e) {
    e.stopPropagation();
    e.currentTarget.classList.toggle("open");
  }

  function addListeners() {
    if (sidebar()) {
      sidebar().removeEventListener("click", sidebarToggle);
      sidebar().addEventListener("click", sidebarToggle);
    }
    if (menuButton()) {
      menuButton().removeEventListener("click", menuToggle);
      menuButton().addEventListener("click", menuToggle);
    }
    if (menu()) {
      document.body.removeEventListener("click", menuClose);
      document.body.addEventListener("click", menuClose);
    }
    document.querySelectorAll("#tabs .has_nested").forEach(function (item) {
      item.removeEventListener("click", onNestedClick);
      item.addEventListener("click", onNestedClick);
    });
  }

  document.addEventListener("DOMContentLoaded", addListeners);
  document.addEventListener("turbolinks:load", addListeners);
})();