function plot_results(T, summaries, P)
%PLOT_RESULTS Generate thesis-ready figures from the EPON DBA summary table.
%
% Output figure groups:
%   1) Normal linear plots vs offered load
%   2) Semilog-y plots for delay/queue-growth metrics
%   3) Heat-map style algorithm-load maps
%   4) Saturation maps
%   5) Per-ONU delay plots under asymmetric traffic
%   6) Radar/polar performance profile at highest asymmetric load
%
% The extra plots are for visual strength in a thesis/defense. The main
% technical interpretation should still come from the normal plots and the
% summary table.

    if ~exist(P.figure_dir, 'dir')
        mkdir(P.figure_dir);
    end

    algs = P.algorithms;
    labels = P.algorithm_labels;

    % ------------------------------------------------------------------
    % A. Main linear plots
    % ------------------------------------------------------------------
    metrics = { ...
        'avgDelay_ms',      'Average Delay (ms)',                    'average_delay'; ...
        'p95Delay_ms',      '95th Percentile Delay (ms)',             'p95_delay'; ...
        'throughput_Mbps',  'Throughput (Mbps)',                      'throughput'; ...
        'actualUtil',       'Actual Utilization',                     'actual_utilization'; ...
        'scheduledUtil',    'Scheduled Utilization',                  'scheduled_utilization'; ...
        'fairness',         'Demand-Normalized Jain Fairness',        'fairness'; ...
        'avgQueue',         'Average Total Queue Length (packets)',   'queue_length'; ...
        'wasted_us',        'Wasted Scheduled Window (us)',           'wasted_window'; ...
        'growthRatio',      'Queue Growth Ratio',                     'queue_growth_ratio' ...
    };

    for tcIdx = 1:numel(P.traffic_cases)
        tc = P.traffic_cases{tcIdx};
        rowsTC = strcmp(T.traffic, tc);

        for m = 1:size(metrics,1)
            metricName = metrics{m,1};
            yLabel = metrics{m,2};
            fileTag = metrics{m,3};

            figure('Visible','off'); hold on; grid on;
            for a = 1:numel(algs)
                [x, y] = get_xy(T, rowsTC, algs{a}, metricName);
                plot(x, y, '-o', 'LineWidth', 1.5, 'MarkerSize', 5, ...
                    'DisplayName', labels{a});
            end

            xlabel('Offered Load, \rho');
            ylabel(yLabel);
            title(sprintf('%s vs Offered Load (%s traffic)', yLabel, tc));
            legend('Location','best');
            saveas(gcf, fullfile(P.figure_dir, sprintf('%s_%s.png', fileTag, tc)));
            close(gcf);
        end
    end

    % ------------------------------------------------------------------
    % B. Semilog-y plots: useful when delay/queue growth changes sharply.
    %    Do not use semilog as the only result; include linear plots too.
    % ------------------------------------------------------------------
    semilogMetrics = { ...
        'avgDelay_ms', 'Average Delay (ms)',                  'semilogy_average_delay'; ...
        'p95Delay_ms', '95th Percentile Delay (ms)',           'semilogy_p95_delay'; ...
        'avgQueue',    'Average Total Queue Length (packets)', 'semilogy_queue_length'; ...
        'growthRatio', 'Queue Growth Ratio',                   'semilogy_queue_growth_ratio' ...
    };

    for tcIdx = 1:numel(P.traffic_cases)
        tc = P.traffic_cases{tcIdx};
        rowsTC = strcmp(T.traffic, tc);

        for m = 1:size(semilogMetrics,1)
            metricName = semilogMetrics{m,1};
            yLabel = semilogMetrics{m,2};
            fileTag = semilogMetrics{m,3};

            figure('Visible','off'); hold on; grid on;
            for a = 1:numel(algs)
                [x, y] = get_xy(T, rowsTC, algs{a}, metricName);
                y = make_positive_for_log(y);
                semilogy(x, y, '-o', 'LineWidth', 1.5, 'MarkerSize', 5, ...
                    'DisplayName', labels{a});
            end

            xlabel('Offered Load, \rho');
            ylabel(yLabel);
            title(sprintf('%s vs Offered Load, Semilog-Y (%s traffic)', yLabel, tc));
            legend('Location','best');
            saveas(gcf, fullfile(P.figure_dir, sprintf('%s_%s.png', fileTag, tc)));
            close(gcf);
        end
    end

    % ------------------------------------------------------------------
    % C. Heat-map style algorithm-load maps.
    %    These are visually strong and show where each algorithm breaks down.
    % ------------------------------------------------------------------
    mapMetrics = { ...
        'avgDelay_ms',     'Average Delay (ms)',             'map_average_delay'; ...
        'p95Delay_ms',     '95th Percentile Delay (ms)',     'map_p95_delay'; ...
        'actualUtil',      'Actual Utilization',             'map_actual_utilization'; ...
        'fairness',        'Demand-Normalized Jain Fairness','map_fairness'; ...
        'avgQueue',        'Average Queue Length (packets)', 'map_queue_length'; ...
        'wasted_us',       'Wasted Scheduled Window (us)',   'map_wasted_window'; ...
        'growthRatio',     'Queue Growth Ratio',             'map_queue_growth_ratio' ...
    };

    for tcIdx = 1:numel(P.traffic_cases)
        tc = P.traffic_cases{tcIdx};
        rowsTC = strcmp(T.traffic, tc);

        for m = 1:size(mapMetrics,1)
            metricName = mapMetrics{m,1};
            cLabel = mapMetrics{m,2};
            fileTag = mapMetrics{m,3};
            M = build_alg_load_matrix(T, rowsTC, algs, P.load_values, metricName);

            figure('Visible','off');
            imagesc(P.load_values, 1:numel(algs), M);
            set(gca, 'YDir', 'normal');
            yticks(1:numel(algs));
            yticklabels(labels);
            xticks(P.load_values);
            xlabel('Offered Load, \rho');
            ylabel('DBA scheme');
            title(sprintf('%s Map (%s traffic)', cLabel, tc));
            cb = colorbar;
            ylabel(cb, cLabel);
            saveas(gcf, fullfile(P.figure_dir, sprintf('%s_%s.png', fileTag, tc)));
            close(gcf);
        end
    end

    % ------------------------------------------------------------------
    % D. Saturation maps: 0 = stable, 1 = saturated/queue growing.
    % ------------------------------------------------------------------
    for tcIdx = 1:numel(P.traffic_cases)
        tc = P.traffic_cases{tcIdx};
        rowsTC = strcmp(T.traffic, tc);
        M = build_alg_load_matrix(T, rowsTC, algs, P.load_values, 'saturated');

        figure('Visible','off');
        imagesc(P.load_values, 1:numel(algs), M);
        set(gca, 'YDir', 'normal');
        yticks(1:numel(algs));
        yticklabels(labels);
        xticks(P.load_values);
        xlabel('Offered Load, \rho');
        ylabel('DBA scheme');
        title(sprintf('Saturation Map (%s traffic): 0 = stable, 1 = saturated', tc));
        cb = colorbar;
        ylabel(cb, 'Saturated flag');
        caxis([0 1]);
        saveas(gcf, fullfile(P.figure_dir, sprintf('map_saturation_%s.png', tc)));
        close(gcf);
    end

    % ------------------------------------------------------------------
    % E. Per-ONU delay figures under asymmetric traffic at highest rho.
    % ------------------------------------------------------------------
    targetTraffic = 'asymmetric';
    targetRho = max(P.load_values);

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(algs)
        s = find_summary(summaries, targetTraffic, algs{a}, targetRho);
        if ~isempty(s)
            plot(1:P.N, s.avg_delay_per_onu_us/1000, '-o', ...
                'LineWidth', 1.5, 'MarkerSize', 5, 'DisplayName', labels{a});
        end
    end
    xlabel('ONU Number');
    ylabel('Average Delay per ONU (ms)');
    title(sprintf('Per-ONU Delay under Asymmetric Traffic, \rho = %.2f', targetRho));
    legend('Location','best');
    saveas(gcf, fullfile(P.figure_dir, 'per_onu_delay_asymmetric.png'));
    close(gcf);

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(algs)
        s = find_summary(summaries, targetTraffic, algs{a}, targetRho);
        if ~isempty(s)
            y = make_positive_for_log(s.avg_delay_per_onu_us/1000);
            semilogy(1:P.N, y, '-o', ...
                'LineWidth', 1.5, 'MarkerSize', 5, 'DisplayName', labels{a});
        end
    end
    xlabel('ONU Number');
    ylabel('Average Delay per ONU (ms)');
    title(sprintf('Per-ONU Delay, Semilog-Y, Asymmetric Traffic, \rho = %.2f', targetRho));
    legend('Location','best');
    saveas(gcf, fullfile(P.figure_dir, 'semilogy_per_onu_delay_asymmetric.png'));
    close(gcf);

    % Grouped bar at highest asymmetric load.
    highRows = strcmp(T.traffic, targetTraffic) & abs(T.rho - targetRho) < 1e-12;
    if any(highRows)
        figure('Visible','off');
        B = NaN(numel(algs), 5);
        for a = 1:numel(algs)
            row = highRows & strcmp(T.alg, algs{a});
            if any(row)
                B(a, :) = [T.avgDelay_ms(row), T.p95Delay_ms(row), ...
                           100*T.actualUtil(row), 100*T.fairness(row), T.growthRatio(row)];
            end
        end
        bar(B);
        grid on;
        xticks(1:numel(algs));
        xticklabels(labels);
        xtickangle(25);
        ylabel('Mixed units: ms, percent, ratio');
        legend({'Avg delay (ms)','P95 delay (ms)','Utilization (%)','Fairness (%)','Growth ratio'}, ...
            'Location','best');
        title(sprintf('High-Load Summary, Asymmetric Traffic, \rho = %.2f', targetRho));
        saveas(gcf, fullfile(P.figure_dir, 'bar_high_load_summary_asymmetric.png'));
        close(gcf);
    end

    % ------------------------------------------------------------------
    % F. Radar / round performance profile.
    %    This is a visual summary, not the primary quantitative evidence.
    % ------------------------------------------------------------------
    plot_radar_profile(T, P, targetTraffic, targetRho, algs, labels);
end

% =====================================================================
% Helper functions
% =====================================================================
function [x, y] = get_xy(T, rowsTC, alg, metricName)
    rows = rowsTC & strcmp(T.alg, alg);
    x = T.rho(rows);
    y = T.(metricName)(rows);
    [x, order] = sort(x);
    y = y(order);
end

function y = make_positive_for_log(y)
    % Semilog plots cannot show zero or negative values. Replace invalid
    % values by a small positive floor for plotting only.
    y = double(y);
    valid = isfinite(y) & y > 0;
    if any(valid)
        floorVal = min(y(valid)) * 0.5;
    else
        floorVal = 1e-9;
    end
    y(~valid) = floorVal;
end

function M = build_alg_load_matrix(T, rowsTC, algs, loads, metricName)
    M = NaN(numel(algs), numel(loads));
    for a = 1:numel(algs)
        for r = 1:numel(loads)
            rows = rowsTC & strcmp(T.alg, algs{a}) & abs(T.rho - loads(r)) < 1e-12;
            if any(rows)
                val = T.(metricName)(rows);
                M(a,r) = val(1);
            end
        end
    end
end

function s = get_summary(summaries, idx)
    if iscell(summaries)
        s = summaries{idx};
    else
        s = summaries(idx);
    end
end

function sOut = find_summary(summaries, traffic, alg, rho)
    sOut = [];
    for idx = 1:numel(summaries)
        s = get_summary(summaries, idx);
        if strcmp(s.traffic_case, traffic) && strcmp(s.algorithm_name, alg) && ...
                abs(s.rho - rho) < 1e-12
            sOut = s;
            return;
        end
    end
end

function plot_radar_profile(T, P, traffic, rho, algs, labels)
    rowsBase = strcmp(T.traffic, traffic) & abs(T.rho - rho) < 1e-12;
    if ~any(rowsBase)
        return;
    end

    % Metrics converted to desirability scores from 0 to 1.
    % Higher score = better. This avoids mixing units on a polar plot.
    raw = NaN(numel(algs), 7);
    for a = 1:numel(algs)
        row = rowsBase & strcmp(T.alg, algs{a});
        if any(row)
            raw(a,:) = [ ...
                T.avgDelay_ms(row), ...        % lower better
                T.p95Delay_ms(row), ...        % lower better
                T.throughput_Mbps(row), ...    % higher better
                T.actualUtil(row), ...         % higher better
                T.fairness(row), ...           % higher better
                T.avgQueue(row), ...           % lower better
                T.growthRatio(row) ...         % lower better
            ];
        end
    end

    scores = NaN(size(raw));
    lowerBetter = [true true false false false true true];
    for j = 1:size(raw,2)
        scores(:,j) = normalize_metric(raw(:,j), lowerBetter(j));
    end

    categories = {'Avg delay','P95 delay','Throughput','Utilization','Fairness','Queue','Stability'};
    theta = linspace(0, 2*pi, numel(categories)+1);

    figure('Visible','off');
    pax = polaraxes;
    hold(pax, 'on');

    for a = 1:numel(algs)
        v = scores(a,:);
        v = [v, v(1)];
        polarplot(pax, theta, v, '-o', 'LineWidth', 1.5, 'MarkerSize', 5, ...
            'DisplayName', labels{a});
    end

    pax.ThetaTick = rad2deg(theta(1:end-1));
    pax.ThetaTickLabel = categories;
    rlim(pax, [0 1]);
    title(sprintf('Normalized Performance Radar, %s Traffic, \rho = %.2f', traffic, rho));
    legend(pax, 'Location', 'bestoutside');
    saveas(gcf, fullfile(P.figure_dir, sprintf('radar_performance_%s_rho_%.2f.png', traffic, rho)));
    close(gcf);
end

function y = normalize_metric(x, lowerBetter)
    x = double(x(:));
    finite = isfinite(x);
    y = NaN(size(x));
    if ~any(finite)
        return;
    end

    xmin = min(x(finite));
    xmax = max(x(finite));
    if abs(xmax - xmin) < 1e-12
        y(finite) = 1;
        return;
    end

    if lowerBetter
        y(finite) = (xmax - x(finite)) / (xmax - xmin);
    else
        y(finite) = (x(finite) - xmin) / (xmax - xmin);
    end

    y = max(min(y, 1), 0);
end
