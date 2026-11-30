%POSTPROCESS_FINAL_STRENGTHENING
% Strengthens the EPON DBA thesis evidence using EXISTING rawResults.
%
% No simulator rerun is performed.
%
% Required input, one of:
%   1) rawResults, summaries, P already in MATLAB workspace, OR
%   2) results/raw_results_v73.mat containing rawResults, summaries, P, OR
%   3) results/raw_results.mat containing rawResults, summaries, P.
%
% Main outputs:
%   results/final_strengthening/seed_level_stats_with_ci.csv
%   results/final_strengthening/per_onu_delay_stats.csv
%   results/final_strengthening/wasted_bandwidth_percent_table.csv
%   results/final_strengthening/ml_ready_per_cycle_sampled.csv
%   results/final_strengthening/simulation_parameter_table.csv
%   results/final_strengthening/asymmetric_threshold_derivation.txt
%   results/final_strengthening/figures/*.png
%
% Thesis use:
%   - Queue trace plots prove persistent queue growth, not a one-cycle spike.
%   - Per-ONU plots show heavy/medium/light ONU impact.
%   - CDF and p99/max delay explain why mean delay can exceed p95 delay.
%   - CI table adds stochastic simulation rigor.
%   - ML-ready CSV is for appendix/future work only, not a claimed ML DBA.

clc;
fprintf('\nEPON DBA final strengthening post-processing\n');
fprintf('No rerun: using existing rawResults.\n\n');

%% ------------------------------------------------------------------------
%  1. Load data if not already in workspace
% -------------------------------------------------------------------------
if ~exist('rawResults','var') || isempty(rawResults)
    if exist(fullfile('results','raw_results_v73.mat'), 'file')
        fprintf('Loading results/raw_results_v73.mat ...\n');
        load(fullfile('results','raw_results_v73.mat'), 'rawResults', 'summaries', 'P', 'T');
    elseif exist(fullfile('results','raw_results.mat'), 'file')
        fprintf('Loading results/raw_results.mat ...\n');
        load(fullfile('results','raw_results.mat'), 'rawResults', 'summaries', 'P', 'T');
    else
        error(['rawResults not found in workspace or results folder. ', ...
               'Run main_epon first, or save rawResults using -v7.3.']);
    end
end

if ~exist('P','var')
    error('Parameter struct P was not found.');
end

if ~exist('T','var')
    summaryCsv = fullfile(P.output_dir, 'summary_results.csv');
    if exist(summaryCsv, 'file')
        T = readtable(summaryCsv);
    else
        warning('summary_results.csv not found. Some summary percentage outputs will be skipped.');
        T = table();
    end
end

outDir = fullfile(P.output_dir, 'final_strengthening');
figDir = fullfile(outDir, 'figures');
if ~exist(outDir, 'dir'), mkdir(outDir); end
if ~exist(figDir, 'dir'), mkdir(figDir); end

nRaw = numel(rawResults);
fprintf('rawResults entries found: %d\n', nRaw);
fprintf('Output folder: %s\n\n', outDir);

%% ------------------------------------------------------------------------
%  2. Simulation parameter table and metric definition notes
% -------------------------------------------------------------------------
write_parameter_table(P, outDir);
write_metric_definition_notes(P, outDir);
write_threshold_derivation(P, outDir);

%% ------------------------------------------------------------------------
%  3. Seed-level statistics with 95%% confidence intervals
% -------------------------------------------------------------------------
seedStats = build_seed_ci_table(rawResults, P);
writetable(seedStats, fullfile(outDir, 'seed_level_stats_with_ci.csv'));
fprintf('Saved seed-level CI table.\n');

%% ------------------------------------------------------------------------
%  4. Wasted bandwidth percentages from existing summary table
% -------------------------------------------------------------------------
if ~isempty(T)
    W = T;
    if any(strcmp(W.Properties.VariableNames, 'wasted_us'))
        W.wastedPctOfDataWindow = 100 * W.wasted_us / P.T_data_us;
        W.wastedPctOfCycle = 100 * W.wasted_us / P.T_cycle_us;
        writetable(W, fullfile(outDir, 'wasted_bandwidth_percent_table.csv'));
        plot_wasted_percent(W, figDir);
        fprintf('Saved wasted bandwidth percent table and plot.\n');
    end
end

%% ------------------------------------------------------------------------
%  5. Queue length evolution plots for asymmetric collapse and stable cases
% -------------------------------------------------------------------------
plot_queue_traces(rawResults, P, figDir);
fprintf('Saved queue evolution plots.\n');

%% ------------------------------------------------------------------------
%  6. Per-ONU delay and heavy/medium/light group statistics
% -------------------------------------------------------------------------
perOnuStats = build_per_onu_delay_stats(rawResults, P);
writetable(perOnuStats, fullfile(outDir, 'per_onu_delay_stats.csv'));
plot_per_onu_delay_bars(perOnuStats, P, figDir);
fprintf('Saved per-ONU delay statistics and plots.\n');

%% ------------------------------------------------------------------------
%  7. Packet delay CDFs using raw packet-level delay logs
% -------------------------------------------------------------------------
plot_delay_cdf(rawResults, P, figDir, outDir);
fprintf('Saved packet-level delay CDF outputs.\n');

%% ------------------------------------------------------------------------
%  8. ML-ready per-cycle dataset sampled from rawResults
% -------------------------------------------------------------------------
ML = build_ml_ready_per_cycle_dataset(rawResults, P, 10);  % sample every 10 cycles
writetable(ML, fullfile(outDir, 'ml_ready_per_cycle_sampled.csv'));
fprintf('Saved sampled per-cycle ML-ready dataset. Rows: %d\n', height(ML));

fprintf('\nFinal strengthening post-processing complete.\n');
fprintf('Use summary/CDF/queue/per-ONU outputs for thesis figures.\n');
fprintf('Use ML-ready CSV only as appendix/future-work evidence, not as a main ML claim.\n');

%% ========================================================================
% Helper functions
% ========================================================================

function write_parameter_table(P, outDir)
    names = {};
    symbols = {};
    values = {};
    units = {};
    notes = {};

    add('Number of ONUs','N', P.N, '', 'Total ONUs in the fixed-cycle EPON model.');
    add('Cycle time','T_cycle_us', P.T_cycle_us, 'microseconds', 'Fixed upstream polling cycle.');
    add('Guard time','T_guard_us', P.T_guard_us, 'microseconds', 'Guard interval between upstream ONU windows.');
    add('Available data window','T_data_us', P.T_data_us, 'microseconds', 'T_cycle - N*T_guard.');
    add('Maximum ONU window','W_max_us', P.W_max_us, 'microseconds', 'Equal capped ONU window for fixed/limited service.');
    add('Packet time','T_pkt_us', P.T_pkt_us, 'microseconds', 'Packet transmission time used in the simulator.');
    add('Packet size','packet_bits', P.packet_bits, 'bits', 'Packet size used for throughput conversion.');
    add('RTT','RTT_us', P.RTT_us, 'microseconds', 'Round-trip propagation delay added to packet delay.');
    add('Simulation cycles','num_cycles', P.num_cycles, 'cycles', 'Total cycles simulated per seed.');
    add('Warm-up cycles','warmup_cycles', P.warmup_cycles, 'cycles', 'Initial cycles excluded from metrics.');
    add('Load values','load_values', mat2str(P.load_values), '', 'Offered load sweep.');
    add('Seeds','seeds', mat2str(P.seeds), '', 'Independent random seeds.');
    add('Algorithms','algorithms', strjoin(P.algorithms, ', '), '', 'Compared fixed-cycle service rules.');
    add('Traffic cases','traffic_cases', strjoin(P.traffic_cases, ', '), '', 'Symmetric and demand-asymmetric traffic.');

    Param = table(names(:), symbols(:), values(:), units(:), notes(:), ...
        'VariableNames', {'parameter','symbol_or_field','value','unit','note'});
    writetable(Param, fullfile(outDir, 'simulation_parameter_table.csv'));

    function add(parameter, symbol, value, unit, note)
        names{end+1} = parameter; %#ok<AGROW>
        symbols{end+1} = symbol; %#ok<AGROW>
        values{end+1} = char(string(value)); %#ok<AGROW>
        units{end+1} = unit; %#ok<AGROW>
        notes{end+1} = note; %#ok<AGROW>
    end
end

function write_metric_definition_notes(P, outDir)
    fid = fopen(fullfile(outDir, 'metric_definitions.txt'), 'w');
    fprintf(fid, 'Metric definitions for EPON DBA thesis\n');
    fprintf(fid, '======================================\n\n');
    fprintf(fid, 'avgDelay_ms: mean packet delay after warm-up. Delay is cycle-quantized and includes RTT.\n');
    fprintf(fid, 'p95Delay_ms: 95th percentile of packet delay. Note: mean can exceed p95 if fewer than 5%% of packets have very large delay.\n');
    fprintf(fid, 'p99Delay_ms: 99th percentile of packet delay, added to expose tail delay hidden above p95.\n');
    fprintf(fid, 'maxDelay_ms: maximum observed packet delay in the simulated post-warmup interval.\n');
    fprintf(fid, 'throughput_Mbps: mean served packets per cycle converted to Mbps using packet_bits and T_cycle.\n');
    fprintf(fid, 'actualUtil: actual used transmission window / available data window.\n');
    fprintf(fid, 'scheduledUtil: scheduled grant window / available data window.\n');
    fprintf(fid, 'wasted_us: scheduled grant time not used because the ONU queue did not contain enough packets.\n');
    fprintf(fid, 'wastedPctOfDataWindow: 100*wasted_us/T_data_us.\n');
    fprintf(fid, 'fairness: demand-normalized Jain fairness on satisfaction_i = served_i/demand_i.\n');
    fprintf(fid, 'growthRatio: mean total queue length in final third / mean total queue length in first third after warmup.\n');
    fprintf(fid, 'saturated: growthRatio > 2. Used as a practical queue-instability flag.\n\n');
    fprintf(fid, 'Delay floor = T_cycle + RTT = %.3f us = %.3f ms.\n', ...
        P.T_cycle_us + P.RTT_us, (P.T_cycle_us + P.RTT_us)/1000);
    fclose(fid);
end

function write_threshold_derivation(P, outDir)
    N = P.N;
    if N == 16
        w = [0.10 0.10 0.10 0.10, 0.05 0.05 0.05 0.05 0.05 0.05, ...
             0.0167 0.0167 0.0167 0.0167 0.0167 0.0167];
    else
        w = linspace(2.0, 0.5, N);
    end
    w = w / sum(w);
    heavyShare = max(w);
    capacityPackets = P.T_data_us / P.T_pkt_us;
    serviceCapPackets = floor(P.W_max_us / P.T_pkt_us);
    rhoThreshold = serviceCapPackets / (capacityPackets * heavyShare);

    fid = fopen(fullfile(outDir, 'asymmetric_threshold_derivation.txt'), 'w');
    fprintf(fid, 'Asymmetric collapse threshold derivation\n');
    fprintf(fid, '======================================\n\n');
    fprintf(fid, 'The fixed and limited schemes cap each ONU at W_max per cycle.\n');
    fprintf(fid, 'Available packet capacity per full cycle = T_data/T_pkt = %.6f packets/cycle.\n', capacityPackets);
    fprintf(fid, 'Service cap per ONU under fixed/limited = floor(W_max/T_pkt) = %d packets/cycle.\n', serviceCapPackets);
    fprintf(fid, 'Normalized heavy-ONU traffic share = %.6f.\n', heavyShare);
    fprintf(fid, 'Heavy ONU arrival rate = rho * %.6f * %.6f = %.6f*rho packets/cycle.\n', ...
        capacityPackets, heavyShare, capacityPackets*heavyShare);
    fprintf(fid, 'Instability begins when lambda_heavy > service_cap.\n');
    fprintf(fid, 'rho_threshold = %d / (%.6f * %.6f) = %.6f.\n\n', ...
        serviceCapPackets, capacityPackets, heavyShare, rhoThreshold);
    fprintf(fid, 'Therefore, fixed/limited schemes are expected to become unstable just above rho ~= %.3f.\n', rhoThreshold);
    fprintf(fid, 'This explains the observed transition between rho=0.4 and rho=0.5.\n');
    fclose(fid);
end

function Stats = build_seed_ci_table(rawResults, P)
    rows = {};
    for tcIdx = 1:numel(P.traffic_cases)
        traffic = P.traffic_cases{tcIdx};
        for aIdx = 1:numel(P.algorithms)
            alg = P.algorithms{aIdx};
            for rIdx = 1:numel(P.load_values)
                rho = P.load_values(rIdx);
                idx = find_results(rawResults, traffic, alg, rho);
                if isempty(idx), continue; end

                n = numel(idx);
                avgDelay = NaN(n,1); p95Delay = NaN(n,1); p99Delay = NaN(n,1);
                maxDelay = NaN(n,1); thr = NaN(n,1); util = NaN(n,1);
                fair = NaN(n,1); qgr = NaN(n,1); avgQ = NaN(n,1);
                wasted = NaN(n,1);

                for k = 1:n
                    res = get_raw(rawResults, idx(k));
                    d = res.delay_all_us(:)/1000;
                    avgDelay(k) = res.avg_delay_us/1000;
                    p95Delay(k) = res.p95_delay_us/1000;
                    p99Delay(k) = percentile_local(d, 99);
                    maxDelay(k) = max_or_nan(d);
                    thr(k) = res.avg_throughput_Mbps;
                    util(k) = res.avg_actual_utilization;
                    fair(k) = res.jain_satisfaction_fairness;
                    qgr(k) = res.queue_growth_ratio;
                    avgQ(k) = res.avg_queue_length_total;
                    wasted(k) = res.avg_wasted_window_us;
                end

                add_metric('avgDelay_ms', avgDelay);
                add_metric('p95Delay_ms', p95Delay);
                add_metric('p99Delay_ms', p99Delay);
                add_metric('maxDelay_ms', maxDelay);
                add_metric('throughput_Mbps', thr);
                add_metric('actualUtil', util);
                add_metric('fairness', fair);
                add_metric('growthRatio', qgr);
                add_metric('avgQueue', avgQ);
                add_metric('wasted_us', wasted);
            end
        end
    end

    Stats = cell2table(rows, 'VariableNames', ...
        {'traffic','algorithm','rho','metric','nSeeds','mean','std','ci95_low','ci95_high'});

    function add_metric(metricName, x)
        [m, s, lo, hi, nValid] = mean_ci95(x);
        rows(end+1,:) = {traffic, alg, rho, metricName, nValid, m, s, lo, hi}; %#ok<AGROW>
    end
end

function plot_wasted_percent(W, figDir)
    trafficCases = unique(W.traffic, 'stable');
    algs = unique(W.alg, 'stable');
    for tc = 1:numel(trafficCases)
        traffic = trafficCases{tc};
        figure('Visible','off'); hold on; grid on;
        for a = 1:numel(algs)
            alg = algs{a};
            idx = strcmp(W.traffic, traffic) & strcmp(W.alg, alg);
            plot(W.rho(idx), W.wastedPctOfDataWindow(idx), '-o', 'LineWidth', 1.5, 'DisplayName', alg);
        end
        xlabel('Offered load \rho');
        ylabel('Wasted bandwidth (% of data window)');
        title(sprintf('Wasted Scheduled Bandwidth - %s Traffic', traffic));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('wasted_bandwidth_percent_%s.png', safe_name(traffic))));
        close(gcf);
    end
end

function plot_queue_traces(rawResults, P, figDir)
    cases = {0.4, 0.5};
    algs = P.algorithms;
    traffic = 'asymmetric';
    seedPreferred = P.seeds(1);

    for c = 1:numel(cases)
        rho = cases{c};
        figure('Visible','off'); hold on; grid on;
        for a = 1:numel(algs)
            alg = algs{a};
            idx = find_results(rawResults, traffic, alg, rho, seedPreferred);
            if isempty(idx), continue; end
            res = get_raw(rawResults, idx(1));
            totalQ = sum(res.queue_log, 2);
            n = numel(totalQ);
            lastN = min(2000, n);
            x = (n-lastN+1:n) + P.warmup_cycles;
            plot(x, totalQ(n-lastN+1:n), 'LineWidth', 1.2, 'DisplayName', alg);
        end
        xlabel('Cycle number');
        ylabel('Total queue length (packets)');
        title(sprintf('Queue Evolution: Asymmetric Traffic, \rho = %.1f', rho));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('queue_evolution_asymmetric_rho_%s.png', rho_name(rho))));
        close(gcf);
    end

    % Heavy ONU queue trace for collapse case, fixed and excess.
    rho = 0.5;
    selectedAlgs = {'fixed','excess'};
    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(selectedAlgs)
        alg = selectedAlgs{a};
        idx = find_results(rawResults, traffic, alg, rho, seedPreferred);
        if isempty(idx), continue; end
        res = get_raw(rawResults, idx(1));
        q1 = res.queue_log(:,1);
        n = numel(q1);
        lastN = min(2000, n);
        x = (n-lastN+1:n) + P.warmup_cycles;
        plot(x, q1(n-lastN+1:n), 'LineWidth', 1.4, 'DisplayName', sprintf('%s - ONU 1 heavy', alg));
    end
    xlabel('Cycle number');
    ylabel('ONU 1 queue length (packets)');
    title('Heavy ONU Queue Growth at Collapse Threshold (Asymmetric, \rho = 0.5)');
    legend('Location','best');
    saveas(gcf, fullfile(figDir, 'heavy_onu_queue_fixed_vs_excess_asymmetric_rho_0p5.png'));
    close(gcf);
end

function S = build_per_onu_delay_stats(rawResults, P)
    rows = {};
    targetRhos = [0.4 0.5 0.9];
    traffic = 'asymmetric';
    for r = 1:numel(targetRhos)
        rho = targetRhos(r);
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            idx = find_results(rawResults, traffic, alg, rho);
            if isempty(idx), continue; end
            for onu = 1:P.N
                allDelays = [];
                for k = 1:numel(idx)
                    res = get_raw(rawResults, idx(k));
                    if onu <= numel(res.delay_per_onu_us) && ~isempty(res.delay_per_onu_us{onu})
                        allDelays = [allDelays; res.delay_per_onu_us{onu}(:)/1000]; %#ok<AGROW>
                    end
                end
                group = onu_group(P.N, onu);
                rows(end+1,:) = {traffic, alg, rho, onu, group, numel(allDelays), ...
                    mean_or_nan(allDelays), percentile_local(allDelays,95), percentile_local(allDelays,99), max_or_nan(allDelays)}; %#ok<AGROW>
            end
        end
    end
    S = cell2table(rows, 'VariableNames', ...
        {'traffic','algorithm','rho','onu','group','nPackets','avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms'});
end

function plot_per_onu_delay_bars(S, P, figDir)
    targetRhos = unique(S.rho);
    for r = 1:numel(targetRhos)
        rho = targetRhos(r);
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            idx = abs(S.rho-rho) < 1e-9 & strcmp(S.algorithm, alg);
            if ~any(idx), continue; end
            Ssub = S(idx,:);
            figure('Visible','off');
            bar(Ssub.onu, Ssub.avgDelay_ms);
            grid on;
            xlabel('ONU number');
            ylabel('Average packet delay (ms)');
            title(sprintf('Per-ONU Delay: %s, Asymmetric, \rho = %.1f', alg, rho));
            saveas(gcf, fullfile(figDir, sprintf('per_onu_avg_delay_%s_rho_%s.png', safe_name(alg), rho_name(rho))));
            close(gcf);
        end
    end

    % Grouped heavy/medium/light delay at rho=0.5.
    rho = 0.5;
    groups = {'heavy','medium','light'};
    Grows = {};
    for a = 1:numel(P.algorithms)
        alg = P.algorithms{a};
        for g = 1:numel(groups)
            grp = groups{g};
            idx = abs(S.rho-rho)<1e-9 & strcmp(S.algorithm, alg) & strcmp(S.group, grp);
            if any(idx)
                Grows(end+1,:) = {alg, grp, mean_or_nan(S.avgDelay_ms(idx))}; %#ok<AGROW>
            end
        end
    end
    if ~isempty(Grows)
        G = cell2table(Grows, 'VariableNames', {'algorithm','group','avgDelay_ms'});
        writetable(G, fullfile(fileparts(figDir), 'group_delay_heavy_medium_light_rho_0p5.csv'));
    end
end

function plot_delay_cdf(rawResults, P, figDir, outDir)
    traffic = 'asymmetric';
    rho = 0.9;
    maxPoints = 2000;
    cdfRows = {};

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(P.algorithms)
        alg = P.algorithms{a};
        idx = find_results(rawResults, traffic, alg, rho);
        if isempty(idx), continue; end
        d = [];
        for k = 1:numel(idx)
            res = get_raw(rawResults, idx(k));
            d = [d; res.delay_all_us(:)/1000]; %#ok<AGROW>
        end
        [x, f] = ecdf_manual(d);
        [x2, f2] = thin_xy(x, f, maxPoints);
        plot(x2, f2, 'LineWidth', 1.5, 'DisplayName', alg);
        for j = 1:numel(x2)
            cdfRows(end+1,:) = {traffic, alg, rho, x2(j), f2(j)}; %#ok<AGROW>
        end
    end
    xlabel('Packet delay (ms)'); ylabel('Empirical CDF');
    title('Packet Delay CDF: Asymmetric Traffic, \rho = 0.9');
    legend('Location','best');
    saveas(gcf, fullfile(figDir, 'packet_delay_cdf_asymmetric_rho_0p9.png'));
    close(gcf);

    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(P.algorithms)
        alg = P.algorithms{a};
        idx = find_results(rawResults, traffic, alg, rho);
        if isempty(idx), continue; end
        d = [];
        for k = 1:numel(idx)
            res = get_raw(rawResults, idx(k));
            d = [d; res.delay_all_us(:)/1000]; %#ok<AGROW>
        end
        [x, f] = ecdf_manual(d);
        [x2, f2] = thin_xy(x, f, maxPoints);
        semilogx(x2, f2, 'LineWidth', 1.5, 'DisplayName', alg);
    end
    xlabel('Packet delay (ms), log scale'); ylabel('Empirical CDF');
    title('Packet Delay CDF Semilog-X: Asymmetric Traffic, \rho = 0.9');
    legend('Location','best');
    saveas(gcf, fullfile(figDir, 'packet_delay_cdf_semilogx_asymmetric_rho_0p9.png'));
    close(gcf);

    if ~isempty(cdfRows)
        C = cell2table(cdfRows, 'VariableNames', {'traffic','algorithm','rho','delay_ms','cdf'});
        writetable(C, fullfile(outDir, 'packet_delay_cdf_asymmetric_rho_0p9_sampled.csv'));
    end
end

function ML = build_ml_ready_per_cycle_dataset(rawResults, P, sampleEvery)
    rows = {};
    for idx = 1:numel(rawResults)
        res = get_raw(rawResults, idx);
        q = sum(res.queue_log, 2);
        n = numel(q);
        sampleIdx = 1:sampleEvery:n;
        for j = 1:numel(sampleIdx)
            c = sampleIdx(j);
            totalDemand = sum(res.demand_log(c,:));
            totalServed = sum(res.served_log(c,:));
            totalGrant = sum(res.grant_log(c,:));
            totalUsed = sum(res.used_window_log(c,:));
            qDelta = NaN;
            if c < n
                qDelta = q(c+1) - q(c);
            end
            rows(end+1,:) = {res.traffic_case, res.algorithm_name, res.rho, res.seed, ...
                c + P.warmup_cycles, q(c), totalDemand, totalServed, totalGrant, totalUsed, ...
                res.actual_utilization_log(c), res.scheduled_utilization_log(c), res.wasted_window_log(c), ...
                qDelta, res.is_saturated}; %#ok<AGROW>
        end
    end
    ML = cell2table(rows, 'VariableNames', {'traffic','algorithm','rho','seed','cycle', ...
        'totalQueue','arrivalsPackets','servedPackets','grantWindow_us','usedWindow_us', ...
        'actualUtil','scheduledUtil','wasted_us','nextCycleQueueDelta','runSaturated'});
end

function idx = find_results(rawResults, traffic, alg, rho, seed)
    idx = [];
    useSeed = nargin >= 5;
    for i = 1:numel(rawResults)
        r = get_raw(rawResults, i);
        if strcmp(r.traffic_case, traffic) && strcmp(r.algorithm_name, alg) && abs(r.rho-rho) < 1e-9
            if ~useSeed || r.seed == seed
                idx(end+1) = i; %#ok<AGROW>
            end
        end
    end
end

function r = get_raw(rawResults, idx)
    if iscell(rawResults)
        r = rawResults{idx};
    else
        r = rawResults(idx);
    end
end

function [m, s, lo, hi, n] = mean_ci95(x)
    x = x(~isnan(x));
    n = numel(x);
    if n == 0
        m = NaN; s = NaN; lo = NaN; hi = NaN; return;
    end
    m = mean(x);
    if n == 1
        s = NaN; lo = NaN; hi = NaN; return;
    end
    s = std(x, 0);
    t = tcrit95(n-1);
    half = t * s / sqrt(n);
    lo = m - half;
    hi = m + half;
end

function t = tcrit95(df)
    % Two-sided 95% t critical values for common small dfs.
    tableVals = [12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, 2.306, 2.262, ...
                 2.228, 2.201, 2.179, 2.160, 2.145, 2.131, 2.120, 2.110, 2.101, ...
                 2.093, 2.086, 2.080, 2.074, 2.069, 2.064, 2.060, 2.056, 2.052, ...
                 2.048, 2.045, 2.042];
    if df >= 1 && df <= numel(tableVals)
        t = tableVals(df);
    else
        t = 1.96;
    end
end

function y = percentile_local(x, q)
    x = sort(x(:));
    x = x(~isnan(x));
    n = numel(x);
    if n == 0, y = NaN; return; end
    if q <= 0, y = x(1); return; end
    if q >= 100, y = x(end); return; end
    pos = 1 + (n - 1) * q / 100;
    lo = floor(pos); hi = ceil(pos);
    if lo == hi
        y = x(lo);
    else
        y = x(lo) + (pos - lo) * (x(hi)-x(lo));
    end
end

function y = mean_or_nan(x)
    x = x(~isnan(x));
    if isempty(x), y = NaN; else, y = mean(x); end
end

function y = max_or_nan(x)
    x = x(~isnan(x));
    if isempty(x), y = NaN; else, y = max(x); end
end

function [x, f] = ecdf_manual(data)
    data = sort(data(:));
    data = data(~isnan(data));
    n = numel(data);
    if n == 0
        x = NaN; f = NaN; return;
    end
    [x, ~, ic] = unique(data);
    counts = accumarray(ic, 1);
    f = cumsum(counts) / n;
end

function [x2, f2] = thin_xy(x, f, maxPoints)
    if numel(x) <= maxPoints
        x2 = x; f2 = f;
    else
        idx = unique(round(linspace(1, numel(x), maxPoints)));
        x2 = x(idx); f2 = f(idx);
    end
end

function g = onu_group(N, onu)
    if N == 16
        if onu <= 4
            g = 'heavy';
        elseif onu <= 10
            g = 'medium';
        else
            g = 'light';
        end
    else
        g = 'generic';
    end
end

function s = rho_name(rho)
    s = sprintf('%.2f', rho);
    s = strrep(s, '.', 'p');
end

function s = safe_name(str)
    s = char(str);
    s = regexprep(s, '[^A-Za-z0-9_\-]', '_');
end
