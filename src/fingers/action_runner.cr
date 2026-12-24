require "./config"

module Fingers
  class ActionRunner
    @final_shell_command : String | Nil

    def initialize(
      @modifier : String,
      @match : String,
      @hint : String,
      @original_pane : Tmux::Pane,
      @offset : Tuple(Int32, Int32) | Nil,
      @pane_contents : Array(String),
      @mode : String,
      @main_action : String | Nil,
      @ctrl_action : String | Nil,
      @alt_action : String | Nil,
      @shift_action : String | Nil,
    )
    end

    def run
      tmux.set_buffer(match, Fingers.config.use_system_clipboard)

      return if final_shell_command.nil? || final_shell_command.not_nil!.empty?

      cmd_path, *args = Process.parse_arguments(final_shell_command.not_nil!)

      cmd = Process.new(
        cmd_path,
        args,
        input: :pipe,
        output: :pipe,
        error: File.open(::Fingers::Dirs::ROOT / "action-stderr", "a"),
        chdir: original_pane.pane_current_path.presence,
        env: action_env
      )

      cmd.input.print(expanded_match)
      cmd.input.flush
    end

    private getter :match, :modifier, :hint, :original_pane, :offset, :mode, :main_action, :ctrl_action, :alt_action, :shift_action

    def final_shell_command
      return jump if mode == "jump"
      return @final_shell_command if @final_shell_command

      @final_shell_command = action_command
    end

    private def action_command
      case action
      when ":copy:"
        copy
      when ":open:"
        open
      when ":paste:"
        paste
      when nil
        # do nothing
      else
        shell_action
      end
    end

    def copy
      return unless system_copy_command

      system_copy_command
    end

    def open
      return unless system_open_command

      system_open_command
    end

    def jump
      return unless position = offset

      row, column = position
      pane_id = original_pane.pane_id
      `tmux copy-mode -t #{pane_id}`
      `tmux send-keys -t #{pane_id} -X top-line`

      # Moving down from a blank line can follow line ends. A single
      # character can have the same effect in vi mode.
      first_row = (0...row).find { |i| @pane_contents[i].size > 1 } || row
      if first_row > 0
        `tmux send-keys -t #{pane_id} -N #{first_row} -X cursor-down`
        reset_column(pane_id, @pane_contents[first_row])
        row -= first_row
      end

      `tmux send-keys -t #{pane_id} -N #{row} -X cursor-down` if row > 0
      `tmux send-keys -t #{pane_id} -N #{column} -X cursor-right` if column > 0

      nil
    end

    private def reset_column(pane_id, line)
      column = `tmux display-message -p -t #{pane_id} '\#{copy_cursor_x}'`.chomp.to_i?
      return if column == 0

      # start-of-line can cross a wrap. Move left within the screen row
      # when each column corresponds to one cursor step.
      if column && line.ascii_only? && !line.includes?('\t')
        `tmux send-keys -t #{pane_id} -N #{column} -X cursor-left`
      elsif column || @pane_contents.first.empty?
        # tmux 3.0 lacks copy_cursor_x and only sticks after a blank first row.
        `tmux send-keys -t #{pane_id} -X start-of-line`
      end
    end

    def paste
      if original_pane.pane_in_mode
        "tmux send-keys -t #{original_pane.pane_id} -X cancel \; paste-buffer -t #{original_pane.pane_id}"
      else
        "tmux paste-buffer -t #{original_pane.pane_id}"
      end
    end

    def shell_action
      action
    end

    def action_env
      {"MODIFIER" => modifier, "HINT" => hint}
    end

    private property action : String | Nil do
      case modifier
      when "main"
        main_action || Fingers.config.main_action
      when "shift"
        shift_action || Fingers.config.shift_action
      when "alt"
        alt_action || Fingers.config.alt_action
      when "ctrl"
        ctrl_action || Fingers.config.ctrl_action
      end
    end

    def system_copy_command
      return nil unless Fingers.config.use_system_clipboard

      @system_copy_command ||= if program_exists?("pbcopy")
                                 if program_exists?("reattach-to-user-namespace")
                                   "reattach-to-user-namespace"
                                 else
                                   "pbcopy"
                                 end
                               elsif program_exists?("clip.exe")
                                 "clip.exe"
                               elsif program_exists?("wl-copy")
                                 "wl-copy"
                               elsif program_exists?("xclip")
                                 "xclip -selection clipboard"
                               elsif program_exists?("xsel")
                                 "xsel -i --clipboard"
                               elsif program_exists?("putclip")
                                 "putclip"
                               end
    end

    def system_open_command
      @system_open_command ||= if program_exists?("cygstart")
                                 "xargs cygstart"
                               elsif program_exists?("xdg-open")
                                 "xargs xdg-open"
                               elsif program_exists?("open")
                                 "xargs open"
                               end
    end

    def program_exists?(program)
      Process.find_executable(program)
    end

    def tmux
      Tmux.new(Fingers.config.tmux_version)
    end

    # This takes care of some path expansion weirdness when opening paths that start with ~ in MacOS
    def expanded_match
      return match unless should_expand_match?

      Path[match].expand(base: original_pane.pane_current_path, home: Path.home)
    end

    private def should_expand_match?
      action == ":open:" && match.starts_with?("~")
    end

  end
end
