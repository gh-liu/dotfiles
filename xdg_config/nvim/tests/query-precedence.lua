-- Run: nvim --headless -u NONE -l xdg_config/nvim/tests/query-precedence.lua
local root = vim.fn.tempname()
local paths = { root .. '/first', root .. '/second', root .. '/after' }
local parser = vim.fn.fnamemodify(vim.env.VIMRUNTIME, ':h:h:h') .. '/lib/nvim/parser/lua.so'

local function run()
  -- Load Neovim's bundled parser explicitly, without user or plugin runtime paths.
  assert(vim.uv.fs_stat(parser), 'bundled Lua parser not found: ' .. parser)
  assert(vim.treesitter.language.add('lua', { path = parser }))
  for _, path in ipairs(paths) do
    vim.fn.mkdir(path, 'p')
  end
  vim.opt.runtimepath = paths

  local source = 'local value = 1'
  local tree = assert(vim.treesitter.get_string_parser(source, 'lua')):parse()[1]
  local query = vim.treesitter.query
  local count = 0

  local function check(label, files, expected)
    count = count + 1
    local name = 'precedence_' .. count
    local expected_paths = {}
    for _, file in ipairs(files) do
      local dir = paths[file[1]] .. '/queries/lua'
      vim.fn.mkdir(dir, 'p')
      local path = dir .. '/' .. name .. '.scm'
      local out = assert(io.open(path, 'w'))
      out:write(file[3] and ';; extends\n' or '', '(identifier) @', file[2], '\n')
      out:close()
      file.path = path
    end
    for _, index in ipairs(expected) do
      expected_paths[#expected_paths + 1] = files[index].path
    end
    local actual_paths = query.get_files('lua', name)
    assert(vim.deep_equal(actual_paths, expected_paths), label .. ': files: ' .. vim.inspect(actual_paths))
    local parsed = assert(query.get('lua', name), label .. ': query missing')
    local captures = {}
    for id in parsed:iter_captures(tree:root(), source) do
      captures[parsed.captures[id]] = true
    end
    local expected_captures = {}
    for _, index in ipairs(expected) do
      expected_captures[files[index][2]] = true
    end
    assert(vim.deep_equal(captures, expected_captures), label .. ': captures: ' .. vim.inspect(captures))
    print('PASS ' .. label)
  end

  check('first base replaces later base', { { 1, 'first' }, { 2, 'second' } }, { 1 })
  check('later after base is ignored', { { 2, 'plugin' }, { 3, 'after' } }, { 1 })
  check('earlier extension follows base', { { 1, 'extension', true }, { 2, 'plugin' } }, { 2, 1 })
  check('after extension follows base', { { 2, 'plugin' }, { 3, 'extension', true } }, { 1, 2 })
  check('extensions retain runtimepath order', {
    { 1, 'early', true }, { 2, 'base' }, { 3, 'late', true },
  }, { 2, 1, 3 })
  check('single normal base', { { 1, 'single' } }, { 1 })
  check('single after base', { { 3, 'single' } }, { 1 })
  check('single normal extension', { { 1, 'single', true } }, { 1 })
  check('single after extension', { { 3, 'single', true } }, { 1 })
  check('extensions without a base', { { 1, 'early', true }, { 3, 'late', true } }, { 1, 2 })
  -- Change runtimepath itself, independently of the names of the directories.
  vim.opt.runtimepath = { paths[2], paths[1], paths[3] }
  check('reversed runtimepath selects first base', { { 1, 'first' }, { 2, 'second' } }, { 2 })
  print(('All %d query precedence checks passed'):format(count))
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(root, 'rf')
if not ok then
  io.stderr:write(err .. '\n')
  vim.cmd.cquit(1)
end
