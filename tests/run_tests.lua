-- Pure-LuaJIT test suite for spinedcard.koplugin (runs without KOReader runtime).
-- Usage: luajit tests/run_tests.lua

local passed, failed = 0, 0

local function assert_eq(actual, expected, name)
    if actual == expected then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write(string.format("FAIL [%s]: expected %s, got %s\n",
            name, tostring(expected), tostring(actual)))
    end
end

local function assert_true(cond, name)
    assert_eq(not not cond, true, name)
end

-- 1. Verify all .lua files parse cleanly under LuaJIT
local lua_files = {
    "_meta.lua", "main.lua", "pluginutil.lua",
    "lib/bookdata.lua", "lib/cache.lua", "lib/colors.lua", "lib/fonts.lua",
    "lib/highlight_formatter.lua", "lib/locale.lua", "lib/pngexport.lua", "lib/prefs.lua", "lib/realbook.lua",
    "lib/screensaver.lua", "lib/statsdb.lua", "lib/updater.lua", "lib/wallpaper.lua",
    "views/about.lua", "views/card_view.lua",
    "widgets/colorwheelwidget.lua", "widgets/coverframe.lua",
    "widgets/richtextbox.lua", "widgets/statcell.lua", "widgets/svgicon.lua",
}
for _, f in ipairs(lua_files) do
    local chunk, err = loadfile(f)
    assert_true(chunk ~= nil, "loadfile:" .. f .. (err and (" (" .. err .. ")") or ""))
end

-- 2. Stub minimal KOReader modules to test pure-Lua helpers in lib/bookdata.lua
package.preload["datastorage"] = function() return { getSettingsDir = function() return "." end, getDataDir = function() return "." end } end
package.preload["docsettings"] = function() return { open = function() return nil end } end
package.preload["ffi/util"] = function() return { template = function(s) return s end } end
package.preload["gettext"] = function()
    local g = function(s) return s end
    return setmetatable({ pgettext = function(_, s) return s end }, { __call = function(_, s) return g(s) end })
end
package.preload["logger"] = function() return { warn = function() end, dbg = function() end, info = function() end } end
package.preload["util"] = function() return { splitToArray = function(s) return { s } end } end
package.preload["libs/libkoreader-lfs"] = function() return { attributes = function() return nil end } end
package.preload["optmath"] = function() return { round = function(x) return math.floor(x + 0.5) end } end
package.preload["luasettings"] = function() return { open = function() return { readSetting = function() end, saveSetting = function() end, flush = function() end } end } end

local StubCache = { load = function() end, save = function() end, hasCover = function() return false end, coverPath = function() return "" end }
local StubStatsDb = { withDb = function() end }
local BookData = assert(loadfile("lib/bookdata.lua"))({
    Locale = { _ = function(s) return s end },
    Cache = StubCache,
    StatsDb = StubStatsDb,
})

-- Test BookData.finalize() with cached chapter progress
local card = BookData.finalize({
    title = "Test Book",
    current_page = 50,
    total_pages = 200,
    percent = 25,
    chapter_pages_read = 10,
    chapter_pages_total = 40,
    chapter_pages_left = 30,
    total_time = 600,
    pages_read = 50,
})
assert_eq(card.chapter_pages_read, 10, "finalize preserves chapter_pages_read")
assert_eq(card.chapter_pages_total, 40, "finalize preserves chapter_pages_total")
assert_eq(card.chapter_pages_left, 30, "finalize preserves chapter_pages_left")
assert_eq(card.finished, false, "finalize unfinished at 25%")

local finished_card = BookData.finalize({
    title = "Done Book",
    status = "complete",
    percent = 100,
})
assert_eq(finished_card.finished, true, "finalize marks status=complete as finished")

-- 3. Test RealBook page-line tier calculation (2..12 lines)
package.preload["ffi/blitbuffer"] = function() return {} end
package.preload["ui/font"] = function() return { getFace = function() return {} end } end
package.preload["ui/geometry"] = function() return { new = function(_, t) return t end } end
package.preload["ui/widget/textwidget"] = function() return { new = function(_, t) return t end } end
package.preload["ui/widget/container/centercontainer"] = function() return { new = function(_, t) return t end } end

local StubPrefs = {
    read = function(_, _k, d) return d end,
    readBool = function(_, _k, d) return d end,
    readInt = function(_, _k, d) return d end,
}
local RealBook = assert(loadfile("lib/realbook.lua"))({
    Prefs = StubPrefs,
    Locale = { _ = function(s) return s end },
})

assert_eq(RealBook._numLines(nil), 4, "numLines(nil) defaults to 4")
assert_eq(RealBook._numLines(50), 2, "numLines(50) -> tier 2")
assert_eq(RealBook._numLines(100), 2, "numLines(100) -> tier 2")
assert_eq(RealBook._numLines(101), 3, "numLines(101) -> tier 3")
assert_eq(RealBook._numLines(350), 4, "numLines(350) -> tier 4")
assert_eq(RealBook._numLines(1000), 7, "numLines(1000) -> tier 7")
assert_eq(RealBook._numLines(12000), 11, "numLines(12000) -> tier 11")
assert_eq(RealBook._numLines(12001), 12, "numLines(12001) -> tier 12")

-- 4. Test Fonts.resolveStyledName & chapter_line default
local stub_widget = { extend = function(_, t) return t end, new = function(_, t) return t end }
package.preload["ui/widget/checkbutton"] = function() return stub_widget end
package.preload["ui/widget/confirmbox"] = function() return stub_widget end
package.preload["ui/widget/container/framecontainer"] = function() return stub_widget end
package.preload["ui/widget/horizontalspan"] = function() return stub_widget end
package.preload["ui/widget/container/inputcontainer"] = function() return stub_widget end
package.preload["ui/widget/container/leftcontainer"] = function() return stub_widget end
package.preload["ui/widget/sortwidget"] = function() return stub_widget end
package.preload["ui/widget/spinwidget"] = function() return stub_widget end
package.preload["ui/widget/verticalspan"] = function() return stub_widget end
package.preload["ui/uimanager"] = function() return {} end
package.preload["ui/size"] = function() return { padding = { default = 10 }, line = { thin = 1 } } end
package.preload["device"] = function() return { screen = { scaleBySize = function(_, n) return n end } } end

local Fonts = assert(loadfile("lib/fonts.lua"))({
    Prefs = StubPrefs,
    Locale = { _ = function(s) return s end },
})
assert_eq(Fonts.getDefaultName("chapter_line"), "NotoSans-Italic.ttf", "chapter_line default font")
assert_eq(Fonts.resolveStyledName("NotoSans-Regular.ttf", true), "NotoSans-Italic.ttf", "Regular -> Italic")
assert_eq(Fonts.resolveStyledName("NotoSans-Italic.ttf", false), "NotoSans-Regular.ttf", "Italic -> Regular")
assert_eq(Fonts.resolveStyledName("NotoSerif-Bold.ttf", true), "NotoSerif-BoldItalic.ttf", "Bold -> BoldItalic")
assert_eq(Fonts.resolveStyledName("CustomFont.ttf", true), "CustomFont-Italic.ttf", "Custom -> Custom-Italic")

-- 5. Test RichTextBox HTML parsing and inline word wrapping
package.preload["ui/widget/widget"] = function()
    return {
        extend = function(_, t)
            local cls = t or {}
            cls.__index = cls
            function cls:new(o)
                o = setmetatable(o or {}, cls)
                if o.init then o:init() end
                return o
            end
            return cls
        end,
    }
end
package.preload["ui/rendertext"] = function()
    return {
        sizeUtf8Text = function(_, _x, _w, _face, text)
            return { x = #text * 8, y_top = 12, y_bottom = 3 }
        end,
        renderUtf8Text = function(_, _bb, _x, _b, _face, text)
            return #text * 8
        end,
    }
end

local RichTextBox = assert(loadfile("widgets/richtextbox.lua"))()
local clean, segs = RichTextBox.parseHtml("this text <i>contains italic</i> as well")
assert_eq(clean, "this text contains italic as well", "parseHtml clean text")
assert_eq(#segs, 3, "parseHtml splits into 3 runs")
assert_eq(segs[1].style, nil, "segment 1 regular")
assert_eq(segs[2].text, "contains italic", "segment 2 text")
assert_eq(segs[2].style, "italic", "segment 2 italic")
assert_eq(segs[3].style, nil, "segment 3 regular")

local rtb = RichTextBox:new{
    segments = segs,
    faces = { regular = { size = 15 }, italic = { size = 15 } },
    width = 120,
    line_height = 20,
    max_lines = 2,
}
assert_eq(rtb:getSize().h, 40, "RichTextBox truncates to max_lines=2 (40px)")

-- 6. Validate all 9 locale .po files (non-empty msgstr and matching placeholders)
local locales = { "de", "en", "es", "fr", "hu", "pt_BR", "pt_PT", "uk", "zh_CN" }
local function extract_placeholders(s)
    local out = {}
    for ph in s:gmatch("%%%%?[0-9]*[ds]") do out[#out + 1] = ph end
    return table.concat(out, ",")
end
for _, lang in ipairs(locales) do
    local f = assert(io.open("locale/" .. lang .. ".po", "r"))
    local content = f:read("*a")
    f:close()
    local empty_count, mismatch_count = 0, 0
    for msgid, msgstr in content:gmatch('msgid "([^\n]+)"\nmsgstr "([^\n]*)"') do
        if msgstr == "" then
            empty_count = empty_count + 1
        elseif extract_placeholders(msgid) ~= extract_placeholders(msgstr) then
            mismatch_count = mismatch_count + 1
            io.stderr:write(string.format("Placeholder mismatch in %s.po: %s -> %s\n", lang, msgid, msgstr))
        end
    end
    assert_eq(empty_count, 0, lang .. ".po has zero empty msgstr")
    assert_eq(mismatch_count, 0, lang .. ".po placeholders match")
end

print(string.format("Tests finished: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
