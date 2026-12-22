(function () {
  "use strict";
  document.querySelectorAll(".tbl").forEach(function (box) {
    var body = box.querySelector("tbody"), find = box.querySelector(".find"), all = box.querySelector(".all");
    var shown = body.querySelectorAll("tr:not(.more)").length;
    // after sorting, the first rows are the visible ones
    function cut() {
      Array.prototype.forEach.call(body.rows, function (r, i) { r.classList.toggle("more", i >= shown); });
    }
    box.querySelectorAll("th button").forEach(function (b, col) {
      b.addEventListener("click", function () {
        var th = b.parentNode, num = th.classList.contains("n");
        var down = th.getAttribute("aria-sort") ? th.getAttribute("aria-sort") === "ascending" : num;
        box.querySelectorAll("th").forEach(function (h) { h.removeAttribute("aria-sort"); });
        th.setAttribute("aria-sort", down ? "descending" : "ascending");
        Array.prototype.slice.call(body.rows).sort(function (a, z) {
          var x = a.cells[col].getAttribute("data-k"), y = z.cells[col].getAttribute("data-k");
          if (x === "" || y === "") return (x === "") - (y === "");   // empty cells stay last
          var d = isNaN(x) || isNaN(y) ? x.localeCompare(y) : x - y;
          return down ? -d : d;
        }).forEach(function (r) { body.appendChild(r); });
        cut();
      });
    });
    if (find) find.addEventListener("input", function () {
      var q = find.value.trim().toLowerCase();
      box.classList.toggle("searching", q !== "");
      Array.prototype.forEach.call(body.rows, function (r) {
        r.classList.toggle("hide", q !== "" && r.textContent.toLowerCase().indexOf(q) < 0);
      });
    });
    if (all) all.addEventListener("click", function () {
      var open = box.classList.toggle("open");
      if (!all.dataset.t) all.dataset.t = all.textContent;
      all.textContent = open ? "Show fewer" : all.dataset.t;
    });
  });
  var links = document.querySelectorAll("nav.toc a");
  if (window.IntersectionObserver) {
    var seen = new IntersectionObserver(function (es) {
      es.forEach(function (e) {
        if (e.isIntersecting) links.forEach(function (a) { a.classList.toggle("on", a.getAttribute("href") === "#" + e.target.id); });
      });
    }, { rootMargin: "0px 0px -70% 0px" });
    document.querySelectorAll("main h2[id]").forEach(function (h) { seen.observe(h); });
  }
}());
