local t = require('test.testutil')
local n = require('test.functional.testnvim')()

local describe, it = t.describe, t.it
local clear = n.clear
local feed = n.feed
local eq = t.eq
local api = n.api
local exec_lua = n.exec_lua

describe('BrutalVim EASY mode (--easy)', function()
  local function setup_easy_with_mock_clipboard(initial_clip_lines, initial_clip_type)
    clear({ args = { '--easy' } })
    exec_lua(function(init_lines, init_type)
      _G._mock_clip = {
        ['+'] = { lines = init_lines or { 'FOO' }, regtype = init_type or 'v' },
        ['*'] = { lines = { '' }, regtype = 'v' },
      }
      vim.g.clipboard = {
        name = 'brutal_mock_clipboard',
        copy = {
          ['+'] = function(lines, regtype)
            _G._mock_clip['+'] = { lines = vim.deepcopy(lines), regtype = regtype }
          end,
          ['*'] = function(lines, regtype)
            _G._mock_clip['*'] = { lines = vim.deepcopy(lines), regtype = regtype }
          end,
        },
        paste = {
          ['+'] = function()
            local c = _G._mock_clip['+']
            return { vim.deepcopy(c.lines), c.regtype }
          end,
          ['*'] = function()
            local c = _G._mock_clip['*']
            return { vim.deepcopy(c.lines), c.regtype }
          end,
        },
      }
    end, initial_clip_lines, initial_clip_type)
  end

  describe('cut and paste clipboard synchronization', function()
    it('cutting when no prior copy was done overwrites stale clipboard ("FOO")', function()
      -- Pre-populate OS clipboard with stale "FOO"
      setup_easy_with_mock_clipboard({ 'FOO' }, 'l')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'hello world', 'target: ' })
      api.nvim_win_set_cursor(0, { 1, 6 }) -- on 'world'

      -- Select 'world' with Shift+Right (Select mode) and cut with Ctrl+X
      feed('<S-Right><S-Right><S-Right><S-Right><S-Right><C-x>')
      eq({ 'hello ', 'target: ' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Move to end of line 2 and paste with Ctrl+V: must paste 'world', NOT 'FOO'
      api.nvim_win_set_cursor(0, { 2, 8 })
      feed('<C-v>')
      eq({ 'hello ', 'target: world' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting overwrites previously copied text (Select mode & Normal mode)', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'FIRST_COPY', 'SECOND_CUT', 'dest: ' })

      -- 1. Select FIRST_COPY with Shift+End and copy with Ctrl+C
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<S-End><C-c>')

      -- 2. Move to SECOND_CUT, select with Shift+End, and cut with Ctrl+X
      api.nvim_win_set_cursor(0, { 2, 0 })
      feed('<S-End><C-x>')
      eq({ 'FIRST_COPY', '', 'dest: ' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- 3. Paste in Normal mode: must paste SECOND_CUT, NOT FIRST_COPY
      api.nvim_win_set_cursor(0, { 3, 6 })
      feed('<C-v>')
      eq({ 'FIRST_COPY', '', 'dest: SECOND_CUT' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- 4. Also verify paste in Insert mode pastes SECOND_CUT
      feed('a+<C-v><Esc>')
      eq({ 'FIRST_COPY', '', 'dest: SECOND_CUT+SECOND_CUT' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('pasting over a selection does not clobber the clipboard for subsequent pastes', function()
      setup_easy_with_mock_clipboard({ 'NEW' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'replace_one replace_two' })
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><S-Right><C-v>')
      eq({ 'NEW replace_two' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Second paste should still paste 'NEW', not 'replace_one'
      api.nvim_win_set_cursor(0, { 1, 4 })
      feed('<S-End><C-v>')
      eq({ 'NEW NEW' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)
  end)

  describe('multi-line cut and paste (two lines)', function()
    it('cutting two lines with Shift+Down on a 3-line buffer pastes both lines intact', function()
      -- Even if 1 line was previously copied, cutting 2 lines must paste both cut lines
      setup_easy_with_mock_clipboard({ 'OLD_SINGLE_LINE' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'line one', 'line two', 'line three' })
      api.nvim_win_set_cursor(0, { 1, 0 })

      -- Select first two full lines and cut
      feed('<S-Down><S-Down><C-x>')
      eq({ 'line three' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Paste back at start of remaining line: both lines must be restored cleanly
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<C-v>')
      eq({ 'line one', 'line two', 'line three' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines with Shift+Down on a 2-line buffer selects and pastes both lines', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'first line', 'second line' })
      api.nvim_win_set_cursor(0, { 1, 0 })

      -- 1st Shift+Down reaches line 2 col 0; 2nd Shift+Down extends to end of line 2
      feed('<S-Down><S-Down><C-x>')
      eq({ '' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Paste in Normal mode: both lines must be pasted
      feed('<C-v>')
      eq({ 'first line', 'second line' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('typing two lines in Insert mode and cutting upward with Shift+Up pastes both lines', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { '' })
      -- Type 2 lines in Insert mode, select both upward with Shift+Up twice, cut, then paste
      feed('ialpha line<CR>beta line<S-Up><S-Up><C-x>')
      eq({ '' }, api.nvim_buf_get_lines(0, 0, -1, false))

      feed('<C-v><Esc>')
      eq({ 'alpha line', 'beta line' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines when the second line is empty preserves both lines on paste', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'header', '', 'footer' })
      api.nvim_win_set_cursor(0, { 1, 0 })

      feed('<S-Down><S-Down><C-x>')
      eq({ 'footer' }, api.nvim_buf_get_lines(0, 0, -1, false))

      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<C-v>')
      eq({ 'header', '', 'footer' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines via Visual Line (Vj) or count (2<C-x>) pastes both lines in Normal and Insert mode', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'row 1', 'row 2', 'row 3' })
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('2<C-x>')
      eq({ 'row 3' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Paste in Normal mode on an empty buffer
      api.nvim_buf_set_lines(0, 0, -1, false, { '' })
      feed('<C-v>')
      eq({ 'row 1', 'row 2' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Paste in Insert mode on an empty buffer
      api.nvim_buf_set_lines(0, 0, -1, false, { '' })
      feed('i<C-v><Esc>')
      eq({ 'row 1', 'row 2' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines preserves both lines even when OS paste strips trailing newline (Wayland wl-paste --no-newline)', function()
      clear({ args = { '--easy' } })
      exec_lua(function()
        _G._raw_os_clip = 'FOO'
        vim.g.clipboard = {
          name = 'wayland_wl_paste_no_newline_mock',
          copy = {
            ['+'] = function(lines, _)
              _G._raw_os_clip = table.concat(lines, '\n')
            end,
            ['*'] = function(_, _) end,
          },
          paste = {
            ['+'] = function()
              -- Simulate `wl-paste --no-newline` + systemlist(..., 1): strips 1 trailing '\n' and returns NO regtype
              local s = _G._raw_os_clip:gsub('\n$', '')
              return vim.split(s, '\n', { plain = true })
            end,
            ['*'] = function()
              return { '' }
            end,
          },
        }
      end)

      api.nvim_buf_set_lines(0, 0, -1, false, { 'line A', 'line B', 'line C' })
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<S-Down><S-Down><C-x>')
      eq({ 'line C' }, api.nvim_buf_get_lines(0, 0, -1, false))

      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<C-v>')
      eq({ 'line A', 'line B', 'line C' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines selected via mouse drag pastes both lines and overwrites prior copy', function()
      setup_easy_with_mock_clipboard({ 'PRIOR_COPY' }, 'v')
      n.command('set mouse=a')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'mouse line 1', 'mouse line 2', 'after' })
      -- Drag mouse from (row 1, col 0) to (row 2, col 12) (enters Select mode via selectmode=mouse,key)
      api.nvim_input_mouse('left', 'press', '', 0, 0, 0)
      api.nvim_input_mouse('left', 'drag', '', 0, 1, 12)
      api.nvim_input_mouse('left', 'release', '', 0, 1, 12)

      feed('<C-x>')
      eq({ '', 'after' }, api.nvim_buf_get_lines(0, 0, -1, false))

      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<C-v>')
      eq({ 'mouse line 1', 'mouse line 2', 'after' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('cutting two lines without any OS clipboard provider still pastes both lines', function()
      clear({ args = { '--easy' } })
      exec_lua(function()
        vim.g.loaded_clipboard_provider = 0
        vim.g.clipboard = false
      end)

      api.nvim_buf_set_lines(0, 0, -1, false, { 'no-prov 1', 'no-prov 2' })
      api.nvim_win_set_cursor(0, { 1, 0 })
      feed('<S-Down><S-Down><C-x>')
      eq({ '' }, api.nvim_buf_get_lines(0, 0, -1, false))

      feed('<C-v>')
      eq({ 'no-prov 1', 'no-prov 2' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)
  end)

  describe('Ctrl+Z undo and Ctrl+Y redo multi-step history', function()
    it('maintains multiple undo and redo steps in Normal mode', function()
      setup_easy_with_mock_clipboard({ 'PASTED' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'base' })
      -- Step 1: append ' one'
      feed('A one<Esc>')
      eq({ 'base one' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Step 2: append ' two'
      feed('A two<Esc>')
      eq({ 'base one two' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Step 3: append ' three'
      feed('A three<Esc>')
      eq({ 'base one two three' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Step 4: paste 'PASTED' at end
      feed('$<Right><C-v>')
      eq({ 'base one two threePASTED' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Undo all 4 steps one by one with Ctrl+Z
      feed('<C-z>')
      eq({ 'base one two three' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ 'base one two' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ 'base one' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ 'base' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Redo all 4 steps one by one with Ctrl+Y
      feed('<C-y>')
      eq({ 'base one' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y>')
      eq({ 'base one two' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y>')
      eq({ 'base one two three' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y>')
      eq({ 'base one two threePASTED' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('maintains multiple undo and redo steps inside Insert mode', function()
      setup_easy_with_mock_clipboard({ 'CLIP' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { '' })
      -- Stay in Insert mode across 3 distinct steps: type 'A', paste 'CLIP', type 'B'
      feed('iA<C-v>B')
      eq({ 'ACLIPB' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Undo 3 steps in Insert mode
      feed('<C-z>')
      eq({ 'ACLIP' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ 'A' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ '' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Redo all 3 steps in Insert mode with Ctrl+Y
      feed('<C-y>')
      eq({ 'A' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y>')
      eq({ 'ACLIP' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y><Esc>')
      eq({ 'ACLIPB' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('Ctrl+Z and Ctrl+Y work cleanly even while Select mode highlight is active', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { 'start' })
      feed('A edited<Esc>')
      eq({ 'start edited' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Highlight text with Shift+Left (Select mode), then press Ctrl+Z:
      -- must undo ' edited', NOT overwrite selection with literal 'u'
      feed('0<S-Right><S-Right><S-Right><C-z>')
      eq({ 'start' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Highlight again and press Ctrl+Y: must redo ' edited'
      feed('0<S-Right><S-Right><C-y>')
      eq({ 'start edited' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)

    it('maintains per-line undo and redo steps when typing multiple lines in Insert mode', function()
      setup_easy_with_mock_clipboard({ 'FOO' }, 'v')

      api.nvim_buf_set_lines(0, 0, -1, false, { '' })
      feed('ifirst<CR>second<CR>third')
      eq({ 'first', 'second', 'third' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Undo 3 lines one step at a time
      feed('<C-z>')
      eq({ 'first', 'second' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ 'first' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-z>')
      eq({ '' }, api.nvim_buf_get_lines(0, 0, -1, false))

      -- Redo all 3 lines one step at a time with Ctrl+Y
      feed('<C-y>')
      eq({ 'first' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y>')
      eq({ 'first', 'second' }, api.nvim_buf_get_lines(0, 0, -1, false))
      feed('<C-y><Esc>')
      eq({ 'first', 'second', 'third' }, api.nvim_buf_get_lines(0, 0, -1, false))
    end)
  end)
end)
