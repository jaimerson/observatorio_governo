require "rails_helper"
require "open3"
require "tmpdir"

# Runs the real script in a throwaway git repository, with a fake `gh` that answers from files.
RSpec.describe "script/deploy_needed.sh" do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = Pathname(dir)
      @repo = @dir.join("repo").tap(&:mkpath)
      @api = @dir.join("api").tap(&:mkpath)
      fake_gh
      git("init", "-q")
      @deployed = commit("app/a.rb" => "1", "README.md" => "1")
      example.run
    end
  end

  def fake_gh
    @dir.join("bin").mkpath
    @dir.join("bin/gh").write(<<~SH)
      #!/bin/sh
      case "$2" in
        *statuses*) id="${2%/statuses*}"; cat "#{@api}/${id##*/}" ;;
        *) cat "#{@api}/ids" ;;
      esac
    SH
    @dir.join("bin/gh").chmod(0o755)
  end

  def git(*args)
    config = %w[-c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false]
    out, status = Open3.capture2e("git", *config, *args, chdir: @repo.to_s)
    raise out unless status.success?
    out.strip
  end

  def commit(files)
    files.each do |path, content|
      file = @repo.join(path)
      file.dirname.mkpath
      content ? file.write(content) : file.delete
    end
    git("add", "-A")
    git("commit", "-q", "-m", "change")
    git("rev-parse", "HEAD")
  end

  # Newest first, as the API returns them; nil is a deployment that never succeeded.
  def deployments(*urls)
    @api.join("ids").write(urls.each_index.map { |id| "#{id}\n" }.join)
    urls.each_with_index { |url, id| @api.join(id.to_s).write(url ? "url:#{url}\n" : "") }
  end

  def url_for(sha) = "https://github.com/someone/project/commit/#{sha}"

  def run_script(sha)
    env = { "PATH" => "#{@dir.join('bin')}:#{ENV['PATH']}", "GITHUB_REPOSITORY" => "someone/project" }
    out, @reason, status = Open3.capture3(env, Rails.root.join("script/deploy_needed.sh").to_s, sha, chdir: @repo.to_s)
    expect(status).to be_success, @reason
    out.strip
  end

  it "skips when only documentation changed, and says why" do
    deployments(url_for(@deployed))
    head = commit("README.md" => "2", "CLAUDE.md" => "1", "LICENSE" => "1", "docs/é/x.md" => "1", "docs/a.png" => "1",
                  ".github/ISSUE_TEMPLATE/bug.yml" => "1")

    expect(run_script(head)).to eq("deploy=false")
    expect(@reason).to include("only documentation changed", "README.md")
  end

  it "deploys when documentation and code changed together" do
    deployments(url_for(@deployed))

    expect(run_script(commit("README.md" => "2", "app/a.rb" => "2"))).to eq("deploy=true")
    expect(@reason).to include("app/a.rb")
  end

  it "deploys for workflow files and for Markdown outside the docs" do
    deployments(url_for(@deployed))

    expect(run_script(commit(".github/workflows/deploy.yml" => "1"))).to eq("deploy=true")
    @deployed = git("rev-parse", "HEAD")
    deployments(url_for(@deployed))
    expect(run_script(commit("app/views/page.md" => "1"))).to eq("deploy=true")
  end

  it "does not let a docs-only commit hide code that was never deployed" do
    deployments(nil, url_for(@deployed))
    commit("app/a.rb" => "2")

    expect(run_script(commit("README.md" => "2"))).to eq("deploy=true")
  end

  it "deploys when code was moved into the docs" do
    deployments(url_for(@deployed))

    expect(run_script(commit("app/a.rb" => nil, "docs/a.rb" => "1"))).to eq("deploy=true")
  end

  it "deploys when the last deployed commit is unknown" do
    head = commit("README.md" => "2")

    [ [], [ nil ], [ "" ], [ "https://example.com" ], [ url_for("0" * 40) ], [ "", url_for(@deployed) ] ].each do |urls|
      deployments(*urls)
      expect(run_script(head)).to eq("deploy=true"), urls.inspect
    end
  end

  it "deploys when the API fails" do
    expect(run_script(commit("README.md" => "2"))).to eq("deploy=true")
  end
end
