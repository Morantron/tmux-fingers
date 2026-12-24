require "../../spec_helper"

private class JumpRunner < Fingers::ActionRunner
  getter commands = [] of String
  property cursor_x : Int32? = nil

  def `(command : String)
    commands << command
    command.starts_with?("tmux display-message") ? cursor_x.to_s : ""
  end
end

private def jump_commands(lines, row, column, cursor_x)
  pane = Tmux::Pane.from_json({
    pane_id: "%1", window_id: "@1", pane_width: 10, pane_height: 3,
    pane_current_path: "/", pane_in_mode: false, window_zoomed_flag: false,
  }.to_json)
  runner = JumpRunner.new(
    modifier: "main", match: "1234", hint: "k", original_pane: pane,
    pane_contents: lines, offset: {row, column}, mode: "jump",
    main_action: nil, ctrl_action: nil, alt_action: nil, shift_action: nil,
  )
  runner.cursor_x = cursor_x
  runner.jump
  runner.commands
end

describe Fingers::ActionRunner do
  it "resets the column after leading blank rows, before moving down to the match" do
    commands = jump_commands(["", "0123456789", "* 1234"], 2, 2, cursor_x: 10)
    commands.should eq [
      "tmux copy-mode -t %1",
      "tmux send-keys -t %1 -X top-line",
      "tmux send-keys -t %1 -N 1 -X cursor-down",
      "tmux display-message -p -t %1 '\#{copy_cursor_x}'",
      "tmux send-keys -t %1 -N 10 -X cursor-left",
      "tmux send-keys -t %1 -N 1 -X cursor-down",
      "tmux send-keys -t %1 -N 2 -X cursor-right",
    ]
  end

  it "stays on the wrapped row when the cursor is already in the first column" do
    commands = jump_commands(["X", "    1234"], 1, 4, cursor_x: 0)
    commands.should_not contain("tmux send-keys -t %1 -X start-of-line")
    commands.last.should eq "tmux send-keys -t %1 -N 4 -X cursor-right"
  end

  it "only resets after a blank first row when tmux lacks copy_cursor_x" do
    reset = "tmux send-keys -t %1 -X start-of-line"
    jump_commands(["", "* 1234"], 1, 2, cursor_x: nil).should contain(reset)
    jump_commands(["X", "    1234"], 1, 4, cursor_x: nil).should_not contain(reset)
  end
end
