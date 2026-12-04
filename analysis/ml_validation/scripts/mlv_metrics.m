function s = mlv_metrics(yTrue, yPred, score)
% mlv_metrics  Classification metrics, positive class = +1.
%   confusion = [TP FN; FP TN]  (rows: true +1 / -1, columns: predicted +1 / -1)

    yTrue = yTrue(:); yPred = yPred(:);
    TP = sum(yTrue == 1 & yPred == 1);
    FN = sum(yTrue == 1 & yPred == -1);
    FP = sum(yTrue == -1 & yPred == 1);
    TN = sum(yTrue == -1 & yPred == -1);
    if TP + FN + FP + TN ~= numel(yTrue)
        error('Predictions must be +1 or -1.');
    end
    s.n = numel(yTrue);
    s.accuracy = (TP + TN) / s.n;
    s.TPR = TP / (TP + FN);
    s.TNR = TN / (TN + FP);
    s.balancedAccuracy = (s.TPR + s.TNR) / 2;
    s.TP = TP; s.FN = FN; s.FP = FP; s.TN = TN;
    s.predictedPositiveFraction = (TP + FP) / s.n;
    if nargin >= 3 && ~isempty(score) && numel(unique(score)) > 1
        [~, ~, ~, s.AUC] = perfcurve(yTrue, score(:), 1);
    else
        s.AUC = 0.5;
    end
end
