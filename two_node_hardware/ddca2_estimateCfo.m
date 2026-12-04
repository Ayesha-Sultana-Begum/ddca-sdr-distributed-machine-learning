function [cfoHz, strengthDb] = ddca2_estimateCfo(samples, sampleRate, maxAbsHz)
% ddca2_estimateCfo  Carrier-frequency offset of a DBPSK capture.
%
% The professor's DBPSK symbols are +-0.55 with rectangular pulses, so
% squaring the signal removes the data and leaves a pure tone at 2*CFO.
% The FFT peak of samples.^2 within |2*CFO| <= 2*maxAbsHz gives the CFO.
%
% strengthDb = peak / median of that band. Pure noise gives about
% 10-12 dB; a received packet gives far more. Bins within 20 Hz of DC
% are skipped (a residual DC offset would otherwise win); a CFO below
% 10 Hz needs no correction.

    if nargin < 3
        maxAbsHz = 10e3;
    end

    x = samples(:);
    nfft = 2 ^ nextpow2(numel(x));

    spectrum = abs(fft(x .^ 2, nfft)) .^ 2;

    f = (0:nfft - 1).' * sampleRate / nfft;
    f(f >= sampleRate / 2) = f(f >= sampleRate / 2) - sampleRate;

    band = abs(f) <= 2 * maxAbsHz & abs(f) >= 20;
    bandIndex = find(band);

    [peak, k] = max(spectrum(bandIndex));
    floorLevel = median(spectrum(bandIndex));

    strengthDb = 10 * log10(peak / max(floorLevel, realmin));
    cfoHz = f(bandIndex(k)) / 2;
end
