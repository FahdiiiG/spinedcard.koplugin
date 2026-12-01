--[[
    RichTextBox — Lightweight inline mixed-style text widget using KOReader's
    RenderText directly (no MuPDF/HTML engine overhead).

    Supports inline regular, italic, bold, and bold_italic runs on the same
    line with greedy word-wrapping and max_lines ellipsis truncation.
]]--

local Blitbuffer = require("ffi/blitbuffer")
local Geom       = require("ui/geometry")
local RenderText = require("ui/rendertext")
local Widget     = require("ui/widget/widget")

local RichTextBox = Widget:extend{
    segments    = nil,   -- { { text = "...", style = nil|"italic"|"bold"|"bold_italic" }, ... }
    faces       = nil,   -- { regular = face, italic = face, bold = face, bold_italic = face }
    width       = 200,
    line_height = nil,
    max_lines   = nil,
    fgcolor     = Blitbuffer.COLOR_BLACK,
}

local function decodeEntities(s)
    s = s:gsub("&nbsp;", " ")
    s = s:gsub("&amp;", "&")
    s = s:gsub("&lt;", "<")
    s = s:gsub("&gt;", ">")
    s = s:gsub("&quot;", "\"")
    s = s:gsub("&#39;", "'")
    s = s:gsub("&apos;", "'")
    return s
end

local function styleName(b_depth, i_depth)
    if b_depth > 0 and i_depth > 0 then return "bold_italic" end
    if i_depth > 0 then return "italic" end
    if b_depth > 0 then return "bold" end
    return nil
end

-- Parse simple inline HTML (<i>, <em>, <b>, <strong>) into clean text + styled segments.
function RichTextBox.parseHtml(html, fallback_text)
    if type(html) ~= "string" or html == "" then
        local t = type(fallback_text) == "string" and fallback_text or ""
        return t, { { text = t, style = nil } }
    end

    local segments = {}
    local clean_parts = {}
    local b_depth, i_depth = 0, 0
    local pos, len = 1, #html

    local function pushText(raw)
        if not raw or raw == "" then return end
        local decoded = decodeEntities(raw)
        if decoded == "" then return end
        clean_parts[#clean_parts + 1] = decoded
        local st = styleName(b_depth, i_depth)
        local prev = segments[#segments]
        if prev and prev.style == st then
            prev.text = prev.text .. decoded
        else
            segments[#segments + 1] = { text = decoded, style = st }
        end
    end

    while pos <= len do
        local lt = html:find("<", pos, true)
        if not lt then
            pushText(html:sub(pos))
            break
        end
        if lt > pos then
            pushText(html:sub(pos, lt - 1))
        end
        local gt = html:find(">", lt + 1, true)
        if not gt then
            pushText(html:sub(lt))
            break
        end
        local tag = html:sub(lt + 1, gt - 1):match("^%s*(.-)%s*$"):lower()
        local tag_name = tag:match("^/?([a-z0-9]+)")
        local is_close = tag:sub(1, 1) == "/"
        if tag_name == "i" or tag_name == "em" then
            i_depth = is_close and math.max(0, i_depth - 1) or (i_depth + 1)
        elseif tag_name == "b" or tag_name == "strong" then
            b_depth = is_close and math.max(0, b_depth - 1) or (b_depth + 1)
        elseif tag_name == "br" or tag_name == "p" or tag_name == "div" then
            if is_close or tag_name == "br" then pushText(" ") end
        end
        pos = gt + 1
    end

    local clean = table.concat(clean_parts):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    if #segments == 0 then
        local t = type(fallback_text) == "string" and fallback_text or clean
        return t, { { text = t, style = nil } }
    end
    return clean, segments
end

function RichTextBox:_faceFor(style)
    local f = self.faces or {}
    return (style and f[style]) or f.regular
end

function RichTextBox:_measure(text, face)
    if not text or text == "" or not face then return 0 end
    local m = RenderText:sizeUtf8Text(0, self.width, face, text, true, false)
    return (m and m.x) or 0
end

function RichTextBox:init()
    self.width = math.max(1, self.width or 200)
    local base_face = self:_faceFor(nil)
    local base_size = (base_face and base_face.size) or 15
    local lh = self.line_height or math.floor(base_size * 1.3 + 0.5)
    self._line_h = lh

    local metrics = base_face and RenderText:sizeUtf8Text(0, self.width, base_face, "Ag", true, false)
    self._baseline_off = (metrics and metrics.y_top and metrics.y_top > 0)
        and metrics.y_top or math.floor(base_size * 0.9)

    -- Tokenize segments into words and whitespace runs
    local tokens = {}
    for _, seg in ipairs(self.segments or {}) do
        local txt = (seg.text or ""):gsub("[\r\n]+", " ")
        local i = 1
        while i <= #txt do
            local s_start, s_end = txt:find("%s+", i)
            if s_start == i then
                tokens[#tokens + 1] = { text = " ", style = seg.style, is_space = true }
                i = s_end + 1
            elseif s_start then
                tokens[#tokens + 1] = { text = txt:sub(i, s_start - 1), style = seg.style, is_space = false }
                tokens[#tokens + 1] = { text = " ", style = seg.style, is_space = true }
                i = s_end + 1
            else
                tokens[#tokens + 1] = { text = txt:sub(i), style = seg.style, is_space = false }
                break
            end
        end
    end

    -- Greedy line wrapping
    local lines = { { runs = {}, w = 0 } }
    for _, tok in ipairs(tokens) do
        local cur = lines[#lines]
        if tok.is_space and #cur.runs == 0 then
            -- skip leading space on a new line
        else
            local face = self:_faceFor(tok.style)
            local tw = self:_measure(tok.text, face)
            if not tok.is_space and #cur.runs > 0 and (cur.w + tw) > self.width then
                -- Trim trailing space on previous line
                while #cur.runs > 0 and cur.runs[#cur.runs].is_space do
                    local removed = table.remove(cur.runs)
                    cur.w = math.max(0, cur.w - removed.w)
                end
                cur = { runs = {}, w = 0 }
                lines[#lines + 1] = cur
            end
            cur.runs[#cur.runs + 1] = { text = tok.text, face = face, w = tw, is_space = tok.is_space }
            cur.w = cur.w + tw
        end
    end

    -- Truncate to max_lines with ellipsis if needed
    if self.max_lines and #lines > self.max_lines then
        while #lines > self.max_lines do
            table.remove(lines)
        end
        local last = lines[#lines]
        if last then
            local ell = "\u{2026}"
            local ell_w = self:_measure(ell, base_face)
            while #last.runs > 0 and (last.runs[#last.runs].is_space or last.w + ell_w > self.width) do
                local removed = table.remove(last.runs)
                last.w = math.max(0, last.w - removed.w)
            end
            last.runs[#last.runs + 1] = { text = ell, face = base_face, w = ell_w, is_space = false }
            last.w = last.w + ell_w
        end
    end

    self._lines = lines
    self._height = math.max(lh, #lines * lh)
end

function RichTextBox:getSize()
    return Geom:new{ w = self.width, h = self._height }
end

function RichTextBox:paintTo(bb, x, y)
    for idx, line in ipairs(self._lines) do
        local cx = x
        local baseline = y + (idx - 1) * self._line_h + self._baseline_off
        for _, run in ipairs(line.runs) do
            if run.text ~= "" and run.face then
                local adv = RenderText:renderUtf8Text(bb, cx, baseline, run.face, run.text, true, false, self.fgcolor)
                cx = cx + (adv or run.w)
            end
        end
    end
end

return RichTextBox
