# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'json'
require 'pty'

# This spec exercises the executable as a black box (shells out to `exe/fastererer` and asserts on
# exit codes), so its subject is the CLI binary, not a Ruby class
# rubocop:disable-next RSpec/DescribeClass
describe 'Fastererer CLI' do
  include FileHelper

  include_context 'isolated environment'

  describe 'exit status' do
    context 'when there are no scannable files' do
      it 'exits 0' do
        `#{fasterer_bin}`
        expect($CHILD_STATUS.exitstatus).to eq(0)
      end
    end

    context 'when scanned files have no offenses' do
      it 'exits 0' do
        create_file('user.rb', '[].sample')
        `#{fasterer_bin}`
        expect($CHILD_STATUS.exitstatus).to eq(0)
      end
    end

    context 'when a scanned file has offenses' do
      it 'exits 1' do
        create_file('user.rb', '[].shuffle.first')
        `#{fasterer_bin}`
        expect($CHILD_STATUS.exitstatus).to eq(1)
      end
    end

    context 'when the given path does not exist' do
      it 'exits 2' do
        `#{fasterer_bin} no_such_path 2>/dev/null`
        expect($CHILD_STATUS.exitstatus).to eq(2)
      end
    end

    context 'when given an unknown flag' do
      it 'exits 2' do
        `#{fasterer_bin} --nope 2>/dev/null`
        expect($CHILD_STATUS.exitstatus).to eq(2)
      end
    end
  end

  describe 'init subcommand' do
    it 'writes the starter config through the real argument vector' do
      `#{fasterer_bin} init`
      expect(File).to exist(Fastererer::Config::FILE_NAME)
    end

    it 'writes it as UTF-8 in an ASCII locale with an internal encoding set' do
      capture_utf8('init', locale: 'C', ruby_options: '-U')
      starter_config = File.read(Fastererer::Config::FILE_NAME, encoding: 'UTF-8')
      expect(starter_config).to eq(Fastererer::Installer::STUB)
    end

    it 'prints no notice about the file it replaces in an ASCII locale' do
      create_file("café/#{Fastererer::Config::FILE_NAME}")
      _, stderr = Dir.chdir('café') { capture_utf8('init', '--force', locale: 'C') }
      expect(stderr).to be_empty
    end
  end

  describe 'stream routing' do
    before { create_file('bad.rb', '[]*/sa*()') }

    it 'keeps parse-error diagnostics off stdout' do
      expect(`#{fasterer_bin} 2>/dev/null`).not_to include('Unprocessable files were')
    end

    it 'keeps the statistics line on stdout' do
      expect(`#{fasterer_bin} 2>/dev/null`).to include('1 unparsable file found')
    end
  end

  describe 'color output' do
    before { create_file('user.rb', '[].shuffle.first') }

    it 'auto-disables color when STDOUT is piped', :aggregate_failures do
      output = `#{fasterer_bin}`
      expect(output).not_to include("\e[")
      expect(output).to include('user.rb')
    end

    it 'colors the report in a terminal' do
      expect(terminal_output).to include("\e[31muser.rb:1\e[0m")
    end

    it 'prints a plain report in a terminal when NO_COLOR is set', :aggregate_failures do
      output = terminal_output(no_color: '1')
      expect(output).not_to include("\e[")
      expect(output).to include('user.rb:1')
    end

    it 'prints a plain report in a terminal when --no-color is passed', :aggregate_failures do
      output = terminal_output('--no-color')
      expect(output).not_to include("\e[")
      expect(output).to include('user.rb:1')
    end
  end

  describe 'format option' do
    before { create_file('user.rb', '[].shuffle.first') }

    it 'emits valid JSON on stdout with --format=json', :aggregate_failures do
      stdout, _stderr, status = Open3.capture3(fasterer_bin, '--format', 'json')
      shuffle_offense = include('line' => 1, 'rule' => 'Performance/ShuffleFirstVsSample')
      expect(JSON.parse(stdout)['offenses']).to contain_exactly(shuffle_offense)
      expect(status.exitstatus).to eq(1)
    end

    it 'emits a reviewdog record naming the configuration key with -f rdjsonl' do
      stdout, = Open3.capture3(fasterer_bin, '-f', 'rdjsonl')
      diagnostic = JSON.parse(stdout.lines.first.to_s)

      expect(diagnostic).to include('severity' => 'WARNING',
                                    'code' => include('value' => 'shuffle_first_vs_sample'))
    end

    it 'emits a titled workflow command linking the documentation with -f github' do
      stdout, = Open3.capture3(fasterer_bin, '-f', 'github')
      command = '::warning file=user.rb,line=1,title=Performance/ShuffleFirstVsSample::' \
                'shuffle_first_vs_sample: Array#shuffle.first is slower than Array#sample. ' \
                "https://github.com/fastruby/fast-ruby#arrayshufflefirst-vs-arraysample-code\n"

      expect(stdout).to eq(command)
    end

    it 'reports an unknown format on stderr and exits non-zero', :aggregate_failures do
      stdout, stderr, status = Open3.capture3(fasterer_bin, '--format', 'bogus')
      expect(stdout).to be_empty
      expect(stderr).to include('Unknown format')
      expect(status.exitstatus).to eq(2)
    end
  end

  describe 'names that hold a CI log marker' do
    before do
      create_file('::a##[b].rb', '[].shuffle.first')
      create_file('::c##[d].rb', '[]*/sa*()')
    end

    %w[text json rdjsonl].each do |format|
      it "escapes it on both streams as #{format}", :aggregate_failures do
        stdout, stderr, = Open3.capture3(fasterer_bin, '-f', format)
        expect(stdout).to match(/:a\\(x23|u0023)#\[b\]\.rb/)
        expect(stderr).to match(/^\\x3A:c\\x23#\[d\]\.rb - /)
        expect(stdout + stderr).not_to match(/^::|##\[/)
      end
    end
  end

  describe 'names and parse errors outside UTF-8' do
    # The invalid pattern makes Prism quote the bytes in its message
    before do
      File.binwrite('euc_tw.rb', "# encoding: EUC-TW\ncase 1\nin ^\xA4\xA4\n  1\nend\n")
      File.binwrite('café.rb', "# encoding: ISO-8859-1\ncase 1\nin ^\xE9\xE9\n  1\nend\n")
      create_file('piñata/señor.rb', '[].shuffle.first')
      create_file('.fastererer.yml', 'new_speedups: disable')
    end

    Fastererer::Formatters::FORMATS.each_key do |format|
      it "reports every file as #{format}", :aggregate_failures do
        stdout, stderr = capture_utf8('-f', format)
        expect(stderr).to include('euc_tw.rb - ', 'café.rb - ', 'éé: no such local variable')
        expect(stdout).to match(%r{pi(ñ|\\u00f1)ata/se(ñ|\\u00f1)or\.rb})
      end

      # Only a path given as an argument takes the locale's encoding on macOS
      it "reports an offense in an ASCII locale as #{format}", :aggregate_failures do
        stdout, stderr = capture_utf8('-f', format, 'piñata', locale: 'C')
        expect(stdout).to match(%r{pi(ñ|\\u00f1)ata/se(ñ|\\u00f1)or\.rb})
        expect(stderr).to be_empty
      end

      it "reports a parse error in an ASCII locale as #{format}" do
        _, stderr = capture_utf8('-f', format, 'café.rb', locale: 'C')
        expect(stderr).to include('café.rb - ', 'éé: no such local variable')
      end

      it "reports every file with an internal encoding set as #{format}", :aggregate_failures do
        stdout, stderr = capture_utf8('-f', format, locale: 'C', ruby_options: '-U')
        expect(stderr).to include('euc_tw.rb - ', 'café.rb - ')
        expect(stdout).to match(%r{pi(ñ|\\u00f1)ata/se(ñ|\\u00f1)or\.rb})
      end
    end

    it 'reports an unknown flag that is not valid UTF-8', :aggregate_failures do
      stdout, stderr = capture_utf8("--a\xFF")
      expect(stdout).to be_empty
      expect(stderr).to eq("invalid option: --a\uFFFD\n")
    end
  end

  describe 'MCP server' do
    before { create_file('user.rb', '[].shuffle.first') }

    it 'answers over stdio, writing nothing but protocol messages', :aggregate_failures do
      stdout, stderr, status = Open3.capture3(fasterer_bin, '--mcp', stdin_data: mcp_session)
      result = stdout.lines.map { |line| JSON.parse(line) }.last['result']
      expect(result.dig('structuredContent', 'offenses')).to contain_exactly(include('line' => 1))
      expect(stderr).to be_empty
      expect(status).to be_success
    end

    context 'with a project directory outside ASCII and an ASCII locale' do
      let(:project) { File.expand_path('piñata') }

      before { create_file('piñata/vendor/gem.rb', '[].shuffle.first') }

      it 'applies the excludes to an absolute path' do
        session = mcp_session(path: project)
        stdout, = Dir.chdir(project) { capture_utf8('--mcp', locale: 'C', stdin_data: session) }
        expect(stdout.lines.last).to match(/Every Ruby file in \S+ is excluded/)
      end

      it 'inspects a file whose name is outside ASCII too' do
        create_file('piñata/señor.rb', '[].shuffle.first')
        session = mcp_session(path: 'señor.rb')
        stdout, = Dir.chdir(project) { capture_utf8('--mcp', locale: 'C', stdin_data: session) }
        expect(JSON.parse(stdout.lines.last)['result']).to include('isError' => false)
      end
    end
  end

  private

  def mcp_session(path: 'user.rb')
    client_info = { name: 'spec', version: '1' }
    client = { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: client_info }
    inspection = { name: 'fastererer_inspection', arguments: { path: } }
    messages = [
      { id: 1, method: 'initialize', params: client },
      { method: 'notifications/initialized' },
      { id: 2, method: 'tools/call', params: inspection }
    ]

    messages.map { |message| "#{JSON.generate(jsonrpc: '2.0', **message)}\n" }.join
  end

  def capture_utf8(*arguments, locale: nil, ruby_options: nil, **)
    environment = { 'LC_ALL' => locale, 'RUBYOPT' => ruby_options }.compact
    environment['RUBYOPT'] &&= "#{ENV.fetch('RUBYOPT', nil)} #{ruby_options}"
    Open3.capture3(environment, fasterer_bin, *arguments, **).first(2).map do |output|
      output.force_encoding(Encoding::UTF_8)
    end
  end

  def terminal_output(*arguments, no_color: nil)
    PTY.open do |terminal, stdout|
      process_id = spawn({ 'NO_COLOR' => no_color }, fasterer_bin, *arguments, out: stdout)
      stdout.close
      read_until_closed(terminal).tap { Process.wait(process_id) }
    end
  end

  # Linux raises EIO rather than reaching end of file once the other side closes
  def read_until_closed(terminal)
    output = +''
    loop { output << terminal.readpartial(4096) }
  rescue EOFError, Errno::EIO
    output
  end

  def fasterer_bin
    File.expand_path('../../exe/fastererer', __dir__)
  end
end
