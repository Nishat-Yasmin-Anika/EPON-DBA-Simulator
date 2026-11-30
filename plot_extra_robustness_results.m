%PLOT_EXTRA_ROBUSTNESS_RESULTS Plot outputs from extra robustness scripts.
%
% Run this after any of:
%   run_extra_asymmetry_sweep
%   run_extra_cycle_sensitivity
%   run_extra_bursty_subset
%   run_extra_critical_seed_extension
%
% Output:
%   extra_results/figures/*.png

clear; clc;
figDir = fullfile('extra_results','figures');
if ~exist(figDir,'dir'), mkdir(figDir); end

fprintf('Plotting extra robustness results...\n');

plot_asymmetry(figDir);
plot_cycle(figDir);
plot_bursty(figDir);
plot_critical(figDir);

fprintf('Extra robustness plotting complete. Figures: %s\n', figDir);

function plot_asymmetry(figDir)
    file = fullfile('extra_results','asymmetry_sweep','asymmetry_sweep_summary.csv');
    if exist(file,'file') ~= 2, return; end
    S = readtable(file);

    algorithms = unique(string(S.algorithm),'stable');
    for a = 1:numel(algorithms)
        alg = algorithms(a);
        sub = S(string(S.algorithm)==alg,:);
        if isempty(sub), continue; end
        make_heatmap(sub, 'asymmetryLevel', 'rho', 'growthRatio_mean', ...
            sprintf('Queue growth heatmap: %s', alg), 'Asymmetry level', 'Offered load \rho', ...
            fullfile(figDir, sprintf('heatmap_asymmetry_growth_%s.png', sanitize(alg))));
        make_heatmap(sub, 'asymmetryLevel', 'rho', 'saturated_mean', ...
            sprintf('Saturation heatmap: %s', alg), 'Asymmetry level', 'Offered load \rho', ...
            fullfile(figDir, sprintf('heatmap_asymmetry_saturation_%s.png', sanitize(alg))));
    end

    % Collapse boundary: first rho where saturation probability >= 0.5
    rows = [];
    idx = 0;
    Avals = unique(S.asymmetryLevel);
    for a = 1:numel(algorithms)
        alg = algorithms(a);
        for i = 1:numel(Avals)
            A = Avals(i);
            sub = S(string(S.algorithm)==alg & S.asymmetryLevel==A,:);
            sub = sortrows(sub,'rho');
            hit = find(sub.saturated_mean >= 0.5, 1, 'first');
            idx = idx + 1;
            rows(idx).algorithm = alg; %#ok<AGROW>
            rows(idx).asymmetryLevel = A;
            if isempty(hit), rows(idx).collapseRho = NaN; else, rows(idx).collapseRho = sub.rho(hit); end
        end
    end
    B = struct2table(rows);
    writetable(B, fullfile('extra_results','asymmetry_sweep','collapse_boundary_by_asymmetry.csv'));

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(algorithms)
        alg = algorithms(a);
        sub = B(string(B.algorithm)==alg,:);
        plot(sub.asymmetryLevel, sub.collapseRho, '-o', 'LineWidth', 1.5, 'DisplayName', char(alg));
    end
    xlabel('Asymmetry level'); ylabel('First saturated offered load \rho');
    title('Observed stability boundary vs traffic asymmetry');
    legend('Location','best');
    saveas(gcf, fullfile(figDir,'collapse_boundary_vs_asymmetry.png')); close(gcf);
end

function plot_cycle(figDir)
    file = fullfile('extra_results','cycle_sensitivity','cycle_sensitivity_summary.csv');
    if exist(file,'file') ~= 2, return; end
    S = readtable(file);
    algorithms = unique(string(S.algorithm),'stable');
    Tvals = unique(S.T_cycle_us);

    for a = 1:numel(algorithms)
        alg = algorithms(a);
        figure('Visible','off'); hold on; grid on;
        for t = 1:numel(Tvals)
            Tcycle = Tvals(t);
            sub = S(string(S.algorithm)==alg & S.T_cycle_us==Tcycle,:);
            sub = sortrows(sub,'rho');
            errorbar(sub.rho, sub.avgDelay_ms_mean, sub.avgDelay_ms_ci95, '-o', 'LineWidth', 1.4, 'DisplayName', sprintf('%d us',Tcycle));
        end
        xlabel('Offered load \rho'); ylabel('Average delay (ms)');
        title(sprintf('Cycle-time sensitivity: %s', alg));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('cycle_sensitivity_delay_%s.png', sanitize(alg)))); close(gcf);
    end
end

function plot_bursty(figDir)
    file = fullfile('extra_results','bursty_subset','bursty_subset_summary.csv');
    if exist(file,'file') ~= 2, return; end
    S = readtable(file);
    algorithms = unique(string(S.algorithm),'stable');
    trafficModels = unique(string(S.trafficModel),'stable');

    for a = 1:numel(algorithms)
        alg = algorithms(a);
        figure('Visible','off'); hold on; grid on;
        for tm = 1:numel(trafficModels)
            model = trafficModels(tm);
            sub = S(string(S.algorithm)==alg & string(S.trafficModel)==model,:);
            sub = sortrows(sub,'rho');
            errorbar(sub.rho, sub.p99Delay_ms_mean, sub.p99Delay_ms_ci95, '-o', 'LineWidth', 1.4, 'DisplayName', char(model));
        end
        xlabel('Offered load \rho'); ylabel('p99 delay (ms)');
        title(sprintf('Poisson vs ON/OFF bursty traffic: %s', alg));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('bursty_p99_delay_%s.png', sanitize(alg)))); close(gcf);
    end
end

function plot_critical(figDir)
    file = fullfile('extra_results','critical_seed_extension','critical_seed_extension_summary.csv');
    if exist(file,'file') ~= 2, return; end
    S = readtable(file);
    algorithms = unique(string(S.algorithm),'stable');

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(algorithms)
        alg = algorithms(a);
        sub = S(string(S.algorithm)==alg,:);
        sub = sortrows(sub,'rho');
        errorbar(sub.rho, sub.avgDelay_ms_mean, sub.avgDelay_ms_ci95, '-o', 'LineWidth', 1.4, 'DisplayName', char(alg));
    end
    xlabel('Offered load \rho'); ylabel('Average delay (ms)');
    title('Critical asymmetric cases with seeds 6:20');
    legend('Location','best');
    saveas(gcf, fullfile(figDir,'critical_seed_extension_avg_delay.png')); close(gcf);

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(algorithms)
        alg = algorithms(a);
        sub = S(string(S.algorithm)==alg,:);
        sub = sortrows(sub,'rho');
        errorbar(sub.rho, sub.growthRatio_mean, sub.growthRatio_ci95, '-o', 'LineWidth', 1.4, 'DisplayName', char(alg));
    end
    xlabel('Offered load \rho'); ylabel('Queue growth ratio');
    title('Critical asymmetric cases: queue growth with seeds 6:20');
    legend('Location','best');
    saveas(gcf, fullfile(figDir,'critical_seed_extension_queue_growth.png')); close(gcf);
end

function make_heatmap(T, yVar, xVar, zVar, ttl, ylbl, xlbl, fileName)
    xVals = unique(T.(xVar));
    yVals = unique(T.(yVar));
    Z = NaN(numel(yVals), numel(xVals));
    for i = 1:numel(yVals)
        for j = 1:numel(xVals)
            idx = T.(yVar)==yVals(i) & T.(xVar)==xVals(j);
            if any(idx)
                Z(i,j) = mean(T.(zVar)(idx),'omitnan');
            end
        end
    end
    figure('Visible','off');
    imagesc(xVals, yVals, Z); axis xy; colorbar;
    xlabel(xlbl); ylabel(ylbl); title(ttl);
    set(gca,'YTick',yVals);
    saveas(gcf, fileName); close(gcf);
end

function s = sanitize(x)
    s = regexprep(char(x),'[^a-zA-Z0-9]+','_');
end
