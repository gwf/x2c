-- Assemble the mdBook sources in SUMMARY order for Pandoc's Typst writer.
-- Run from docs/src; the website and PDF share the same authored Markdown.
local function read(path)
  local file = assert(io.open(path), 'cannot read ' .. path)
  local text = file:read('*a')
  file:close()
  return text
end

local function normalized(path)
  local parts = {}
  for part in path:gmatch('[^/]+') do
    if part == '..' and #parts > 0 and parts[#parts] ~= '..' then
      table.remove(parts)
    elseif part ~= '.' then
      parts[#parts + 1] = part
    end
  end
  return table.concat(parts, '/')
end

local function relative(page, target)
  return normalized(pandoc.path.directory(page) .. '/' .. target)
end

local function label(page, anchor)
  return page .. '#' .. (anchor or '')
end

-- API signatures and generated metadata are paragraphs too, but are not prose.
local function prose(block)
  if block.t ~= 'Para' then return false end
  if #block.content == 1 and block.content[1].t == 'Code' then return false end
  local text = pandoc.utils.stringify(block)
  return text ~= '' and not text:match('^Source:')
    and not text:match('^Raises:') and not text:match('^See:')
end

function Pandoc()
  -- The PDF job runs from a source checkout without a built compiler.
  local version = assert(read('../../src/cli/requests.x'):match(
    'Compiler%.version%(void%)%s*=>%s*"x2c ([^"]+)"'),
    'src/cli/requests.x defines no Compiler.version')
  local entries, pages = {}, {}
  for line in read('SUMMARY.md'):gmatch('[^\n]+') do
    local part = line:match('^# (.+)')
    local indent, path = line:match('^(%s*)%-?%s*%[.-%]%((.-)%)')
    if path then
      entries[#entries + 1] = {page = path, depth = #indent // 2}
      pages[path] = true
    elseif part and part ~= 'Summary' then
      entries[#entries + 1] = {part = part}
    end
  end

  local blocks = pandoc.List()
  for _, entry in ipairs(entries) do
    if entry.part then
      blocks:insert(pandoc.Header(1, entry.part))
    else
      local page = entry.page
      local source = read(page):gsub('{{#include%s+(.-)}}', function(path)
        return read(relative(page, path))
      end)
      local document = pandoc.read(source, 'commonmark_x-smart')
      local first_heading = true
      local function anchor(raw)
        local id = raw.text:match('^<a id="([^"]+)">')
        if id then
          return pandoc.Span({}, pandoc.Attr(label(page, id)))
        end
      end
      document = document:walk({
        Header = function(h)
          h.identifier = label(page, h.identifier)
          h.level = h.level + entry.depth + 1
          if first_heading then
            first_heading = false
            h.content:insert(pandoc.Span({}, pandoc.Attr(h.identifier)))
            h.identifier = label(page)
          end
          return h
        end,
        RawBlock = function(raw)
          local span = anchor(raw)
          if span then return pandoc.Plain({span}) end
        end,
        RawInline = anchor,
        Table = function(t)
          if page ~= 'library/modules/x2c-c-api.md' then return end
          -- The signature already names the function. Keep its link there
          -- so the signature and source path fit side by side in print.
          t.colspecs = {{'AlignLeft'}, {'AlignLeft'}}
          local head = t.head.rows[1].cells
          head[1] = table.remove(head)
          for _, row in ipairs(t.bodies[1].body) do
            local signature = table.remove(row.cells)
            local name = row.cells[1].contents[1].content[1]
            if name.t == 'Link' then
              name.content = signature.contents[1].content
            else
              row.cells[1] = signature
            end
          end
          return t
        end,
        CodeBlock = function(code)
          local lang = (code.classes[1] or ''):match('^[^,]+')
          if lang == 'x2c' then
            local visible = {}
            for line in (code.text .. '\n'):gmatch('(.-)\n') do
              if not line:match('^%s*~') then visible[#visible + 1] = line end
            end
            code.text = table.concat(visible, '\n')
          end
          code.classes = {} -- Neutral, consistent print typography for all code.
          return code
        end,
        Link = function(link)
          local target = link.target
          if target:match('^%a[%w+.-]*:') or target:match('^//') then return end
          local path, fragment = target:match('^([^#]*)#?(.*)$')
          path = path == '' and page or relative(page, path)
          if pages[path] then
            link.target = '#' .. label(path, fragment)
          elseif path == '../x2c-cheatsheet.pdf' or path == '../x2c-book.pdf' then
            -- The site publishes these generated downloads at its root.
            link.target = 'https://x2c-lang.dev/' .. pandoc.path.filename(path)
          else
            -- Repository files outside the book remain useful online links.
            local repo_path = normalized('docs/src/' .. path)
            link.target = 'https://github.com/gwf/x2c/blob/dev/' .. repo_path
              .. (fragment ~= '' and '#' .. fragment or '')
          end
          return link
        end,
      })
      local previous
      for _, block in ipairs(document.blocks) do
        if previous and prose(previous) and prose(block) then
          blocks:insert(pandoc.RawBlock('typst', '#proseGap'))
        end
        blocks:insert(block)
        previous = block
      end
    end
  end
  return pandoc.Pandoc(blocks, {version = version})
end
