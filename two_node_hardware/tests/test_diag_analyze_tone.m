% test_diag_analyze_tone  SYNTHETIC recordings only (no radio). Runs
% diag_analyze_tone with MATLAB's default path plus ONE copied file, to
% prove it is standalone.
here = fileparts(mfilename('fullpath'));
work = fullfile(fileparts(here), 'results', 'validation', 'SYNTHETIC_tone_test');
if ~isfolder(work), mkdir(work); end
copyfile(fullfile(fileparts(here), 'diag_analyze_tone.m'), work);
restoredefaultpath; addpath(work); cd(work);
fprintf('diag_analyze_tone resolves to: %s\n', which('diag_analyze_tone'));
fprintf('ddca2_config visible: %d, usrpSendVector visible: %d\n', ...
    ~isempty(which('ddca2_config')), ~isempty(which('usrpSendVector')));

fs = 200e3; n = (0:45*fs-1).'; rng(1);
noise = 10^(-70/20) * complex(randn(size(n)), randn(size(n))) / sqrt(2);
keyed = mod(floor(n/fs), 2) == 0 & n >= 5*fs & n < 35*fs;   % 1 s on/off, t = 5..35 s
cases = {
  'SYNTH_tone_cfo1234', noise + keyed .* (10^(-50/20) * exp(1j*2*pi*(20e3+1234)*n/fs)), true
  'SYNTH_noise_only',   noise, false
  'SYNTH_mirror_only',  noise + keyed .* (10^(-50/20) * exp(-1j*2*pi*20e3*n/fs)), false };
ok = true;
for k = 1:size(cases,1)
    iq = single(cases{k,2}); sampleRate = fs; centerFrequency = 915e6;
    startedAt = "SYNTHETIC"; overflowFlags = false(450,1); dataSource = "SYNTHETIC_TEST";
    save([cases{k,1} '.mat'], 'iq','sampleRate','centerFrequency','startedAt','overflowFlags','dataSource');
    s = diag_analyze_tone([cases{k,1} '.mat']);
    pass = s.toneDetected == cases{k,3};
    if cases{k,3}, pass = pass && abs(s.cfoHz - 1234) < 2; end
    fprintf('\n>>> %s: expected detected=%d, got %d, cfo %.1f Hz -> %s\n\n', cases{k,1}, ...
        cases{k,3}, s.toneDetected, s.cfoHz, string(pass));
    ok = ok && pass;
end
fprintf('ALL SYNTHETIC TONE TESTS: %s\n', string(ok));
