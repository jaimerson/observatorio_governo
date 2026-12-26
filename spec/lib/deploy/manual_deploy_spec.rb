require "rails_helper"
require "open3"

# script/manual_deploy.sh against a throwaway git repository, with `gh` and `docker` replaced by fakes.
RSpec.describe "script/manual_deploy.sh" do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  let(:script) { Rails.root.join("script/manual_deploy.sh").to_s }

  before do
    Dir.mkdir("#{@dir}/bin")
    Dir.mkdir("#{@dir}/repo")
    fake "docker", <<~'BASH'
      ref="${@: -1}"
      grep -qx "${ref##*:}" "$FAKE_DIR/images"
    BASH
    fake "gh", <<~'BASH'
      case "$2" in
        *actions/workflows/ci.yml*) echo "$CI_PASSED" ;;
        *statuses*) echo "url:https://github.com/o/r/commit/$DEPLOYED" ;;
        *deployments*) echo 1 ;;
      esac
    BASH
    git "init", "-q"
  end

  def fake(name, body)
    File.write("#{@dir}/bin/#{name}", "#!/usr/bin/env bash\n#{body}")
    File.chmod(0o755, "#{@dir}/bin/#{name}")
  end

  def git(*args)
    identity = %w[-c user.name=spec -c user.email=spec@example.com -c commit.gpgsign=false]
    out, status = Open3.capture2("git", *identity, *args, chdir: "#{@dir}/repo")
    raise "git #{args.first} failed" unless status.success?

    out.strip
  end

  def commit(path)
    FileUtils.mkdir_p(File.dirname("#{@dir}/repo/#{path}"))
    File.write("#{@dir}/repo/#{path}", SecureRandom.hex)
    git "add", "."
    git "commit", "-q", "-m", path
    git "rev-parse", "HEAD"
  end

  def run(sha, rebuild: false, images: [], deployed: sha, ci_passed: 1)
    File.write("#{@dir}/images", images.map { |image| "#{image}\n" }.join)
    env = { "PATH" => "#{@dir}/bin:#{ENV.fetch("PATH")}", "FAKE_DIR" => @dir, "DEPLOYED" => deployed,
            "CI_PASSED" => ci_passed.to_s, "GITHUB_REPOSITORY" => "Owner/Repo" }
    out, err, status = Open3.capture3(env, script, sha, rebuild.to_s, chdir: "#{@dir}/repo")
    [ out.lines(chomp: true).to_h { |line| line.split("=", 2) }, status.success?, err ]
  end

  it "redeploys the image already built for HEAD" do
    head = commit("app/a.rb")

    expect(run(head, images: [ head ])).to start_with({ "deploy" => "true", "sha" => head, "build" => "false" }, true)
  end

  it "redeploys the last deployed commit when HEAD only added documentation" do
    deployed = commit("app/a.rb")
    head = commit("docs/a.md")

    outputs, success = run(head, images: [ deployed ], deployed: deployed)

    expect(success).to be(true)
    expect(outputs).to eq("deploy" => "true", "sha" => deployed, "build" => "false")
  end

  it "fails when HEAD has code that was never built" do
    deployed = commit("app/a.rb")
    head = commit("app/b.rb")

    outputs, success, err = run(head, images: [ deployed ], deployed: deployed)

    expect(success).to be(false)
    expect(outputs).to be_empty
    expect(err).to include("rebuild")
  end

  it "builds HEAD when asked to, if CI passed for it" do
    head = commit("app/a.rb")

    expect(run(head, rebuild: true).first).to eq("deploy" => "true", "sha" => head, "build" => "true")
  end

  it "refuses to build a commit whose CI did not pass" do
    head = commit("app/a.rb")

    outputs, success, err = run(head, rebuild: true, ci_passed: 0)

    expect(success).to be(false)
    expect(outputs).to be_empty
    expect(err).to include("CI has not passed")
  end
end
