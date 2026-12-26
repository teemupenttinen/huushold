// Safari runs this on the page being shared: its title, address, and the selected text or else all of it.
// The slice is a little over SharedItem.textLimit, so the share sheet can tell that a page was longer.
var GetPage = function () {};
GetPage.prototype = {
  run: function (args) {
    var selected = window.getSelection ? String(window.getSelection()).trim() : "";
    var main = document.querySelector("article, main") || document.body;
    args.completionFunction({
      title: document.title || "",
      url: document.URL,
      text: selected || (main ? main.innerText.slice(0, 61000) : ""),
    });
  },
};
var ExtensionPreprocessingJS = new GetPage();
