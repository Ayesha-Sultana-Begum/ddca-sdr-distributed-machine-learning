function mlv_figures()
% mlv_figures  Figures from the saved result CSVs only (no recomputation).
    P = mlv_paths();
    rd = @(f) readtable(fullfile(P.resDir, f), 'TextType', 'string');
    V3a = rd('V3_ddca_heldout_per_round_P1_trainOnlyMinMax.csv');
    V3b = rd('V3_ddca_heldout_per_round_P0_originalPreprocessing.csv');
    V4 = rd('V4_classification_table.csv');
    C1 = rd('C1_objectives_full_data_K2.csv');
    C3 = rd('C3_centralized_vs_distributed.csv');
    R = height(V3a);
    p1 = V4(V4.preprocessing == "P1_trainOnlyMinMax", :);
    pick = @(pat) p1(contains(p1.model, pat), :);
    maj = pick("Majority"); ref = pick("by train-only 5-fold CV"); opt = pick("Closed-form");
    c = lines(6);

    %% Fig 1: held-out accuracy vs rounds
    fig = newFig([100 100 1100 900]);
    tl = tiledlayout(fig, 3, 1, 'TileSpacing', 'compact');
    title(tl, {'Held-out TEST performance of the unchanged two-node DDCA model vs communication round', ...
        sprintf('Covtype, stratified 80/20 split (seed 20261111), n_{test} = %d; software simulation, no radio', maj.nTest)});
    metrics = {'testAccuracy', 'Test accuracy'; 'testBalancedAccuracy', 'Test balanced accuracy'; 'testAUC', 'Test AUC (threshold-free)'};
    for k = 1:3
        ax = nexttile(tl); hold(ax, 'on'); grid(ax, 'on');
        f = metrics{k, 1};
        plot(ax, V3a.round, V3a.(f), '-', 'Color', c(1, :), 'LineWidth', 2, 'DisplayName', 'DDCA, train-only preprocessing (P1)');
        plot(ax, V3b.round, V3b.(f), '--', 'Color', c(2, :), 'LineWidth', 1.5, 'DisplayName', 'DDCA, original preprocessing (P0)');
        yline(ax, ref.(f), '-', 'Color', c(5, :), 'LineWidth', 2, 'DisplayName', sprintf('Reference linear SVM (%.4f)', ref.(f)));
        yline(ax, opt.(f), ':', 'Color', c(4, :), 'LineWidth', 2, 'DisplayName', sprintf('Exact optimum of implemented problem (%.4f)', opt.(f)));
        yline(ax, maj.(f), '-.', 'Color', [0.3 0.3 0.3], 'LineWidth', 1.5, 'DisplayName', sprintf('Majority class (%.4f)', maj.(f)));
        ylabel(ax, metrics{k, 2}); xlim(ax, [1 R]);
        if k == 1, legend(ax, 'Location', 'eastoutside'); end
    end
    xlabel(tl, 'Communication round (two nodes, H = 10000 local steps per node per round)');
    save2(fig, P.figDir, 'fig1_heldout_accuracy_vs_rounds');

    %% Fig 2: valid gap vs rounds (original problem, all data, as in thesis runs)
    fig = newFig([100 100 1100 650]);
    ax = axes(fig); hold(ax, 'on'); grid(ax, 'on'); set(ax, 'YScale', 'log');
    plot(ax, C1.round, C1.gapValid_PwAlpha_minus_D, '-', 'LineWidth', 2.5, 'Color', c(1, :), ...
        'DisplayName', 'Valid gap  P(w(\alpha)) - D(\alpha),  w(\alpha) = A\alpha/\lambda');
    plot(ax, C1.round, C1.gapReported_Ptilde_minus_D, '--', 'LineWidth', 1.5, 'Color', c(2, :), ...
        'DisplayName', 'Previously reported  P~(w_A) - D(\alpha)  (hinge at \lambda m A^Tw; not the dual pair)');
    plot(ax, C1.round, C1.gapBound_PwImpl_minus_D, ':', 'LineWidth', 2, 'Color', c(3, :), ...
        'DisplayName', 'P(w_A) - D(\alpha) at the implemented w_A = A\alpha/2 (valid upper bound)');
    plot(ax, C1.round, C1.Dstar_minus_D, '-', 'LineWidth', 1, 'Color', c(4, :), ...
        'DisplayName', 'D^* - D(\alpha) (true dual suboptimality, closed-form D^*)');
    idx = unique(round(logspace(0, log10(height(C1)), 25)));
    plot(ax, C1.round(idx), 1 - C1.visitedFraction(idx), 'ko', 'MarkerSize', 6, ...
        'DisplayName', '1 - (fraction of examples visited)');
    plot(ax, C1.round, 1 - C1.predictedCoverage, 'k-', 'LineWidth', 0.75, ...
        'DisplayName', '1 - predicted coverage  1 - (1-1/m_k)^{H r}');
    xlabel(ax, 'Communication round'); ylabel(ax, 'Gap (log scale)'); xlim(ax, [1 height(C1)]);
    title(ax, {'Duality gap of the implemented problem vs round (all 581008 examples, two-node rule, software)', ...
        'All curves overlap: the gap equals the fraction of examples not yet visited'});
    legend(ax, 'Location', 'southwest');
    save2(fig, P.figDir, 'fig2_valid_gap_vs_rounds');

    %% Fig 3: centralized vs distributed
    fig = newFig([100 100 1200 550]);
    tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact');
    title(tl, {'Centralized (K = 1) vs distributed (K = 2 two-node rule, K = 8 professor standard\_CoCoA, unchanged)', ...
        'Gap P(w) - D(\alpha) at each method''s own aggregated w (the quantity standard\_CoCoA reports)'});
    xs = {'round', 'Communication round'; 'steps', 'Total local coordinate steps (all nodes)'};
    for k = 1:2
        ax = nexttile(tl); hold(ax, 'on'); grid(ax, 'on'); set(ax, 'YScale', 'log');
        if k == 1
            x1 = C3.round; x2 = C3.round; x8 = C3.round;
        else
            x1 = C3.K1_totalLocalSteps; x2 = C3.K2_totalLocalSteps; x8 = C3.K8_totalLocalSteps;
        end
        plot(ax, x1, C3.K1_PwImpl_minus_D, '-', 'LineWidth', 2, 'DisplayName', 'K = 1 (centralized, 2H steps/round)');
        plot(ax, x2, C3.K2_PwImpl_minus_D, '--', 'LineWidth', 2, 'DisplayName', 'K = 2 (two-node rule, H steps/node)');
        plot(ax, x8, C3.K8_standardCoCoA_reportedGap, ':', 'LineWidth', 2, 'DisplayName', 'K = 8 (standard\_CoCoA, H steps/node)');
        xlabel(ax, xs{k, 2}); ylabel(ax, 'Gap (log scale)');
        legend(ax, 'Location', 'southwest');
    end
    save2(fig, P.figDir, 'fig3_centralized_vs_distributed');

    %% Fig 4: confusion matrices (test set)
    models = {sprintf("DDCA (unchanged), round %d", R), p1(contains(p1.model, "round " + R) & contains(p1.model, "DDCA"), :); ...
        "Exact optimum of implemented problem", opt; "Reference linear SVM (CV)", ref; "Majority class", maj};
    fig = newFig([100 100 1300 380]);
    tl = tiledlayout(fig, 1, 4, 'TileSpacing', 'compact');
    title(tl, 'Confusion matrices on the held-out TEST set (P1 preprocessing). Rows: true class, columns: predicted class; count and row %');
    for k = 1:4
        t = models{k, 2};
        M = [t.TP t.FN; t.FP t.TN];
        ax = nexttile(tl);
        imagesc(ax, M ./ sum(M, 2)); colormap(ax, flipud(gray) * 0.6 + 0.4); clim(ax, [0 1]);
        for i = 1:2
            for j = 1:2
                text(ax, j, i, sprintf('%d\n(%.1f%%)', M(i, j), 100 * M(i, j) / sum(M(i, :))), ...
                    'HorizontalAlignment', 'center', 'FontSize', 10);
            end
        end
        set(ax, 'XTick', 1:2, 'XTickLabel', {'pred +1', 'pred -1'}, 'YTick', 1:2, 'YTickLabel', {'true +1', 'true -1'});
        title(ax, {models{k, 1}, sprintf('acc %.4f, bal. acc %.4f', t.testAccuracy, t.testBalancedAccuracy)}, 'FontSize', 9);
        axis(ax, 'square');
    end
    save2(fig, P.figDir, 'fig4_confusion_matrices_test');
    fprintf('Figures written to %s\n', P.figDir);
end

function fig = newFig(pos)
    fig = figure('Color', 'w', 'Position', pos, 'Visible', 'off');
    theme(fig, "light");
end

function save2(fig, d, name)
    exportgraphics(fig, fullfile(d, name + ".png"), 'Resolution', 170);
    savefig(fig, fullfile(d, name + ".fig"));
    close(fig);
end
