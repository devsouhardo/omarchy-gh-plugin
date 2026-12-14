"""Run: python3 -I test_gh_pulse.py  (no network; checks the parts that guard the UI)."""
import datetime as dt
import importlib.machinery, importlib.util, pathlib, re

here = pathlib.Path(__file__).parent
loader = importlib.machinery.SourceFileLoader("gh_pulse", str(here / "gh-pulse"))
spec = importlib.util.spec_from_loader("gh_pulse", loader)
g = importlib.util.module_from_spec(spec)
loader.exec_module(g)

# Streaks: a 0 today doesn't break a live streak; best streak spans the series.
today = dt.date(2026, 12, 14)
days = {(today - dt.timedelta(i)).isoformat(): c for i, c in enumerate([0, 2, 3, 1, 0, 5, 5, 5, 5])}
s = g.stats(days, today)
assert (s["today"], s["streak"], s["best"], s["total"]) == (0, 3, 4, 26), s
assert len(s["counts"]) == 9 and s["counts"][-1] == 0

# Untrusted strings: only github.com links, only owner/repo names, bounded text.
assert g.safe_url("https://github.com/a/b/pull/1") == "https://github.com/a/b/pull/1"
assert g.safe_url("javascript:alert(1)") == "" and g.safe_url("https://evil.example/x") == ""
assert g.safe_repo("a/b") == "a/b" and g.safe_repo("a/b;rm -rf ~") == "" and g.safe_repo("../x") == ""
markup = '<img src="https://example.invalid/tracker"> <b>hi</b>'
assert g.clean(markup) == markup  # kept literal; the QML renders it as plain text
assert len(g.clean("x" * 1000)) == 160
assert g.notification_url({"subject": {"url": "https://api.github.com/repos/o/r/pulls/5"}}) == ("https://github.com/o/r/pull/5", 5)

# Every Text in the plugin's QML (Label is a Text component) must be plain text.
for qml in here.glob("*.qml"):
    src = qml.read_text()
    texts = len(re.findall(r"\bText\s*\{", src))
    plain = src.count("textFormat: Text.PlainText")
    assert texts == plain, f"{qml.name}: {texts} Text items but {plain} PlainText"
    assert "Text.RichText" not in src and "Text.StyledText" not in src

print("ok")
