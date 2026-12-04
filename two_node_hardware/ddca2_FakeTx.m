classdef ddca2_FakeTx < matlab.System
% ddca2_FakeTx  Offline stand-in for comm.SDRuTransmitter. It records the
% waveform the professor's UNMODIFIED usrpSendVector passes to tx(), so
% the simulation uses exactly the transmitted samples.
%
%   fakeTx = ddca2_FakeTx();
%   usrpSendVector(fakeTx, wTri, 40, T, "A");
%   waveform = fakeTx.lastWaveform();

    properties (Access = private)
        Recorded = complex(zeros(0, 1))
    end

    methods

        function waveform = lastWaveform(obj)
            waveform = obj.Recorded;
        end
    end

    methods (Access = protected)

        function underrun = stepImpl(obj, waveform)
            obj.Recorded = waveform(:);
            underrun = false;
        end

        function flag = isInputSizeMutableImpl(~, ~)
            flag = true;
        end
    end
end
