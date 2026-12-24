require "./spec_helper"
require "../src/tmux"

private class RecordingTmux < Tmux
  getter commands = [] of String

  def exec(cmd)
    commands << cmd
    return "%1" if cmd.starts_with?("new-window")
    {window_id: "@1", window_width: 100, window_height: 40,
     pane_id: "%1", pane_width: 98, pane_height: 38, pane_tty: "/dev/pts/1"}.to_json + "\n\n* 1234\n"
  end
end

private def target_pane(height)
  Tmux::Pane.from_json({
    pane_id: "%0", window_id: "@0", pane_width: 98, pane_height: height,
    pane_current_path: "/", pane_in_mode: false, window_zoomed_flag: false,
  }.to_json)
end

describe Tmux do
  it "fits the pane and its borders after window creation hooks have run" do
    tmux = RecordingTmux.new("3.3a")
    result = tmux.create_window_and_capture(target_pane(20), "[fingers]", "cat", join: false)

    result[:contents].should eq ["", "* 1234"]
    tmux.commands[1].should start_with("display-message -p -t '%1'")
    tmux.commands[1].should end_with("capture-pane -p -t '%0'")
    tmux.commands.last.should eq "resize-window -t @1 -x 100 -y 22"
  end

  it "skips resizing when the pane already fits" do
    tmux = RecordingTmux.new("3.3a")
    tmux.create_window_and_capture(target_pane(38), "[fingers]", "cat")

    tmux.commands.size.should eq 2
    tmux.commands.last.should end_with("capture-pane -p -t '%0' -J")
  end

  it "returns a semantic version for versions without letters" do
    result = Tmux.tmux_version_to_semver("3.1")
    result.major.should eq 3
    result.minor.should eq 1
    result.patch.should eq 0
  end

  it "returns a semantic version for versions with letters" do
    result = Tmux.tmux_version_to_semver("3.1b")
    result.major.should eq 3
    result.minor.should eq 1
    result.patch.should eq 2
  end

  it "returns a semantic version for versions with letters" do
    result = Tmux.tmux_version_to_semver("3.3a")
    result.major.should eq 3
    result.minor.should eq 3
    result.patch.should eq 1
  end

  it "returns comparable semversions" do
    result = Tmux.tmux_version_to_semver("3.0a") >= Tmux.tmux_version_to_semver("3.1")

    result.should eq false
  end
end
