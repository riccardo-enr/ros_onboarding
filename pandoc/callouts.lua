---@diagnostic disable: undefined-global
-- Adapts the LaTeX source for Markdown: note/tip boxes -> GitHub alerts (gfm)
-- or Zensical admonitions (the JSON that pandoc/site.py splits into pages),
-- PDF figures -> the SVGs from figures/build.py.

local gfm = FORMAT:match("gfm") ~= nil

local function callout(el)
  local kind, inner = el.text:match("^\\begin{(%a+)}(.-)\\end{%1}$")
  if kind == "checklist" then
    -- pandoc writes a bullet item that starts with U+2610 as a task-list checkbox
    local list = pandoc.read("\\begin{itemize}" .. inner .. "\\end{itemize}", "latex").blocks[1]
    for _, item in ipairs(list.content) do
      item[1].content:insert(1, pandoc.Space())
      item[1].content:insert(1, pandoc.Str("\u{2610}"))
    end
    return list
  end
  local labels = { note = "Note", tip = "Tip", wip = "Work in progress" }
  if not labels[kind] then
    -- site.py writes Markdown with raw LaTeX allowed, so drop leftovers like \maketitle
    return not gfm and {} or nil
  end
  local blocks = pandoc.read(inner, "latex").blocks
  if gfm then
    -- GitHub has no WIP alert; WARNING is its yellow one
    local alert = kind == "wip" and "WARNING" or kind:upper()
    -- the marker must sit alone on the first line; pandoc 3.14 writes LineBreak as a trailing "\"
    blocks[1].content:insert(1, pandoc.RawInline("markdown", "[!" .. alert .. "]\n"))
    return pandoc.BlockQuote(blocks)
  end
  -- md_in_html admonition: Zensical renders the Markdown inside the div
  local class = kind == "wip" and "warning" or kind
  blocks:insert(1, pandoc.RawBlock("html", '<p class="admonition-title">' .. labels[kind] .. "</p>"))
  return pandoc.Div(blocks, { class = "admonition " .. class, markdown = "1" })
end

local function image(el)
  el.src = el.src:gsub("%.pdf$", ".svg")
  if gfm then
    el.src = "../" .. el.src
  end
  return el
end

-- pipe tables need no column widths and single-line cells
local function table(el)
  local specs = el.colspecs
  for i, spec in ipairs(specs) do
    specs[i] = { spec[1], pandoc.ColWidthDefault }
  end
  el.colspecs = specs
  return el:walk({ Para = function(p) return pandoc.Plain(p.content) end })
end

-- {[} in LaTeX reads as an empty Span, which forces raw HTML
local function span(el)
  if el.identifier == "" and #el.classes == 0 then
    return el.content
  end
end

-- GitHub shows YAML front matter as a table, and site.py drops the metadata,
-- so put title and abstract in the body
local function doc(d)
  local title, subtitle = pandoc.List(), pandoc.List()
  local target = title
  for _, il in ipairs(d.meta.title or {}) do
    if il.t == "LineBreak" then
      target = subtitle
    else
      target:insert(il)
    end
  end
  local head = pandoc.Blocks({ pandoc.Header(1, title) })
  if #subtitle > 0 then
    head:insert(pandoc.Para(pandoc.Emph(subtitle)))
  end
  head:extend(d.meta.abstract or {})
  d.meta = pandoc.Meta({})
  return pandoc.Pandoc(head .. d.blocks, d.meta)
end

return { { Span = span }, { RawBlock = callout, Image = image, Table = table }, { Pandoc = doc } }
