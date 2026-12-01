--[[
    Highlight Formatter Module

    Hooks into KOReader's ReaderHighlight:saveHighlight() to capture
    formatted HTML (<i>, <em>, <b>, <strong>) from EPUB highlights into
    `annotation.formatted_html`, and provides an additive-only backfill
    for existing highlights.
]]--

local logger = require("logger")

local deps = ...
local Prefs = deps and deps.Prefs

local M = {}

local SETTING_CAPTURE = "bookcard_quote_capture_formatting"
local original_saveHighlight = nil
local hooked_highlight = nil

function M.isEnabled()
    if Prefs then
        return Prefs.readBool(SETTING_CAPTURE, true)
    end
    return true
end

function M.setEnabled(v)
    if Prefs then
        Prefs.save(SETTING_CAPTURE, v and true or false)
    end
end

local function extractHtml(document, pos0, pos1)
    if not document or not pos0 or not pos1 then return nil end
    if type(pos0) ~= "string" or type(pos1) ~= "string" then return nil end
    local ok, html = pcall(function()
        return document:getHTMLFromXPointers(pos0, pos1, 0, false)
    end)
    if not ok or type(html) ~= "string" or html == "" then return nil end
    html = html:gsub("^%s*<html[^>]*>", ""):gsub("</html>%s*$", "")
    html = html:gsub("^%s*<body[^>]*>", ""):gsub("</body>%s*$", "")
    if html:match("<[iI]>") or html:match("<[eE][mM]>")
       or html:match("<[bB]>") or html:match("<[sS][tT][rR][oO][nN][gG]>") then
        return html
    end
    return nil
end

function M.init(ui)
    if not ui or not ui.highlight or not ui.rolling then return end
    if hooked_highlight == ui.highlight and original_saveHighlight then return end
    M.cleanup()
    local rh = ui.highlight
    if type(rh.saveHighlight) ~= "function" then return end
    original_saveHighlight = rh.saveHighlight
    hooked_highlight = rh

    rh.saveHighlight = function(self, extend_to_sentence)
        local index = original_saveHighlight(self, extend_to_sentence)
        if index and M.isEnabled() and self.ui and self.ui.rolling
           and self.ui.annotation and self.ui.annotation.annotations then
            local ann = self.ui.annotation.annotations[index]
            if ann and not ann.formatted_html then
                local html = extractHtml(self.ui.document, ann.pos0, ann.pos1)
                if html then
                    ann.formatted_html = html
                    pcall(function()
                        if self.ui.annotation.onAnnotationsModified then
                            self.ui.annotation:onAnnotationsModified(index)
                        end
                        if self.ui.saveSettings then
                            self.ui:saveSettings()
                        end
                    end)
                end
            end
        end
        return index
    end
    logger.dbg("HighlightFormatter: saveHighlight hook installed")
end

function M.cleanup()
    if hooked_highlight and original_saveHighlight then
        hooked_highlight.saveHighlight = original_saveHighlight
    end
    hooked_highlight = nil
    original_saveHighlight = nil
end

-- Additive-only: adds `formatted_html` where missing; never deletes or
-- overwrites existing annotations or their plain `text`.
function M.refreshExistingHighlights(ui)
    if not ui or not ui.document or not ui.annotation or not ui.annotation.annotations then
        return 0, 0
    end
    if not ui.rolling then
        return 0, 0
    end
    local annotations = ui.annotation.annotations
    local updated, total = 0, 0
    for idx, ann in ipairs(annotations) do
        if ann.drawer then
            total = total + 1
            if not ann.formatted_html then
                local html = extractHtml(ui.document, ann.pos0, ann.pos1)
                if html then
                    ann.formatted_html = html
                    updated = updated + 1
                    pcall(function()
                        if ui.annotation.onAnnotationsModified then
                            ui.annotation:onAnnotationsModified(idx)
                        end
                    end)
                end
            end
        end
    end
    if updated > 0 then
        pcall(function()
            if ui.saveSettings then ui:saveSettings() end
        end)
    end
    return updated, total
end

M._extractHtml = extractHtml
return M
