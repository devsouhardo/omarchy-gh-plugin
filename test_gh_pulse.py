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
assert (s["today"], s["streak"], s["best"]) == (0, 3, 4), s

# Tiles. 2026-12-17 is a Thursday: the week starts Sunday the 13th.
today = dt.date(2026, 12, 17)
days = {"2026-12-12": 40, "2026-12-13": 50, "2026-12-14": 1, "2026-12-15": 2, "2026-12-16": 0, "2026-12-17": 4,
        "2026-12-01": 10, "2026-11-30": 7, "2026-11-01": 3, "2026-10-31": 99, "2026-11-17": 6}
s = g.stats(days, today)
assert s["week"] == 57, s
assert [w["count"] for w in s["weekDays"]] == [50, 1, 2, 0, 4, None, None]
assert s["weekDays"][0]["date"] == "2026-12-13"
assert s["month"] == 10 + 40 + 57, s                   # Dec 1..17
assert (s["lastMonth"], s["lastMonthStart"]) == (16, "2026-11-01"), s
# 30 days before today, excluding today: Nov 17..Dec 16 = 6+7+10+40+50+1+2
assert abs(s["avg30"] - 116 / 30) < 1e-9, s
# Sunday itself starts a new week; January's last month is the prior December.
s = g.stats({"2027-01-03": 3, "2027-01-02": 9, "2026-12-31": 5}, dt.date(2027, 1, 3))
assert (s["week"], s["month"], s["lastMonth"], s["lastMonthStart"]) == (3, 12, 5, "2026-12-01"), s
assert s["weekDays"][0]["date"] == "2027-01-03" and s["weekDays"][1]["count"] is None
assert g.stats({}, today)["avg30"] == 0

# Read marks: hidden until the item changes again; keys are validated.
items = [{"key": "n:5", "time": 100}, {"key": "review:o/r#1", "time": 100}, {"key": "ci:o/r#2", "time": 300}]
assert [a["key"] for a in g.unread_only(items, {"n:5": 100, "ci:o/r#2": 200})] == ["review:o/r#1", "ci:o/r#2"]
assert g.KEY_RE.match("n:123") and g.KEY_RE.match("changes:a-b/c.d#9")
assert not g.KEY_RE.match("n:1;rm") and not g.KEY_RE.match("review:../x#1") and not g.KEY_RE.match("n:../../user")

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
