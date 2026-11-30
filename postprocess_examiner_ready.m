%POSTPROCESS_EXAMINER_READY
% Examiner-ready post-processing for the EPON DBA thesis.
%
% Purpose:
%   Strengthens the existing EPON DBA simulation evidence WITHOUT rerunning
%   the stochastic simulator.
%
% Inputs, in priority order:
%   1) rawResults, summaries, P already in the MATLAB base workspace; or
%   2) results/raw_results_v73.mat containing rawResults/summaries/P; or
%   3) results/raw_results.mat containing rawResults/summaries/P.
%
% Optional input:
%   alpha_replay_summary_with_ci.csv in current folder or results/alpha_replay/.
%
% Major outputs:
%   results/examiner_ready/
%       01_algorithm_terminology_mapping.csv
%       02_simulation_parameter_table.csv
%       03_metric_definitions.txt
%       04_validation_checks.csv
%       05_seed_level_stats_with_ci.csv
%       06_delay_tail_cases_mean_gt_p95.csv
%       07_per_onu_delay_stats.csv
%       08_group_delay_heavy_medium_light.csv
%       09_wasted_bandwidth_percent_table.csv
%       10_gain_table_against_limited.csv
%       11_demand_prop_vs_excess_similarity.csv
%       12_asymmetric_threshold_derivation.txt
%       13_literature_positioning_and_limitations.txt
%       14_reproducibility_manifest.txt
%       15_alpha_sensitivity_summary.csv          (if alpha file exists)
%       figures/*.png
%
% Notes:
%   - This file does NOT change the main simulation.
%   - It addresses examiner concerns: terminology, validation, confidence
%     intervals, p99/max/CDF, queue evolution, per-ONU analysis, definitions,
%     reproducibility, and alpha sensitivity framing.
%   - The alpha part is treated only as a sensitivity study, not as a fifth
%     primary DBA algorithm.

clc;
fprintf('\n============================================================\n');
fprintf('EPON DBA examiner-ready post-processing\n');
fprintf('No simulator rerun: using existing rawResults and/or CSVs.\n');
fprintf('============================================================\n\n');

%% ------------------------------------------------------------------------
%  1. Load rawResults / P / summaries
% -------------------------------------------------------------------------
if ~exist('rawResults','var') || isempty(rawResults)
    if exist(fullfile('results','raw_results_v73.mat'), 'file')
        fprintf('Loading results/raw_results_v73.mat ...\n');
        load(fullfile('results','raw_results_v73.mat'), 'rawResults', 'summaries', 'P', 'T');
    elseif exist(fullfile('results','raw_results.mat'), 'file')
        fprintf('Loading results/raw_results.mat ...\n');
        load(fullfile('results','raw_results.mat'), 'rawResults', 'summaries', 'P', 'T');
    else
        error(['rawResults not found. Load raw_results_v73.mat first, ', ...
               'or run this script immediately after main_epon.']);
    end
end

if ~exist('P','var')
    error('Parameter struct P was not found.');
end

% Read the main summary CSV if available.
T = table();
summaryCsv = fullfile(P.output_dir, 'summary_results.csv');
if exist(summaryCsv, 'file')
    T = readtable(summaryCsv);
elseif exist('summary_results.csv','file')
    T = readtable('summary_results.csv');
else
    warning('summary_results.csv not found. Summary-only outputs will be skipped.');
end

outDir = fullfile(P.output_dir, 'examiner_ready');
figDir = fullfile(outDir, 'figures');
if ~exist(outDir, 'dir'), mkdir(outDir); end
if ~exist(figDir, 'dir'), mkdir(figDir); end

fprintf('rawResults entries found: %d\n', numel(rawResults));
fprintf('Output folder: %s\n\n', outDir);

%% ------------------------------------------------------------------------
%  2. Examiner concern: terminology and positioning
% -------------------------------------------------------------------------
Term = write_terminology_mapping(P, outDir);
write_literature_positioning_and_limitations(P, outDir);
write_reproducibility_manifest(P, outDir, rawResults);

%% ------------------------------------------------------------------------
%  3. Methodology documentation: parameters and metric definitions
% -------------------------------------------------------------------------
write_parameter_table(P, outDir);
write_metric_definitions(P, outDir);
write_threshold_derivation(P, outDir);

%% ------------------------------------------------------------------------
%  4. Validation and statistical rigor
% -------------------------------------------------------------------------
V = build_validation_checks(rawResults, P);
writetable(V, fullfile(outDir, '04_validation_checks.csv'));
fprintf('Saved validation checks.\n');

Stats = build_seed_ci_table(rawResults, P);
writetable(Stats, fullfile(outDir, '05_seed_level_stats_with_ci.csv'));
fprintf('Saved seed-level mean/std/95%% CI table.\n');

Tail = find_mean_gt_p95_cases(Stats);
writetable(Tail, fullfile(outDir, '06_delay_tail_cases_mean_gt_p95.csv'));
fprintf('Saved mean-greater-than-p95 tail explanation table.\n');

plot_ci_main_metrics(Stats, P, figDir);

%% ------------------------------------------------------------------------
%  5. Delay tail evidence: CDF, p99, max delay
% -------------------------------------------------------------------------
plot_delay_cdf_set(rawResults, P, figDir, outDir);
fprintf('Saved packet-level delay CDF and tail outputs.\n');

%% ------------------------------------------------------------------------
%  6. Queue evolution and collapse/stability traces
% -------------------------------------------------------------------------
plot_queue_traces(rawResults, P, figDir);
fprintf('Saved queue evolution plots.\n');

%% ------------------------------------------------------------------------
%  7. Per-ONU / heavy-medium-light analysis
% -------------------------------------------------------------------------
PerOnu = build_per_onu_delay_stats(rawResults, P);
writetable(PerOnu, fullfile(outDir, '07_per_onu_delay_stats.csv'));

GroupDelay = build_group_delay_table(PerOnu);
writetable(GroupDelay, fullfile(outDir, '08_group_delay_heavy_medium_light.csv'));

plot_per_onu_delay_bars(PerOnu, P, figDir);
plot_group_delay(GroupDelay, P, figDir);
fprintf('Saved per-ONU and group delay outputs.\n');

%% ------------------------------------------------------------------------
%  8. Wasted bandwidth and gains
% -------------------------------------------------------------------------
if ~isempty(T)
    W = build_wasted_bandwidth_table(T, P);
    writetable(W, fullfile(outDir, '09_wasted_bandwidth_percent_table.csv'));
    plot_wasted_percent(W, figDir);

    Gains = build_gain_table(T);
    writetable(Gains, fullfile(outDir, '10_gain_table_against_limited.csv'));

    Sim = build_similarity_table(T);
    writetable(Sim, fullfile(outDir, '11_demand_prop_vs_excess_similarity.csv'));

    plot_gain_bars(Gains, figDir);
    fprintf('Saved wasted bandwidth, gain, and similarity tables.\n');
end

%% ------------------------------------------------------------------------
%  9. Alpha sensitivity outputs if available
% -------------------------------------------------------------------------
alphaFile = find_alpha_summary_file();
if ~isempty(alphaFile)
    fprintf('Alpha replay summary found: %s\n', alphaFile);
    A = readtable(alphaFile);
    writetable(A, fullfile(outDir, '15_alpha_sensitivity_summary.csv'));
    plot_alpha_sensitivity(A, figDir);
    write_alpha_sensitivity_notes(outDir);
else
    write_no_alpha_notes(outDir);
end

%% ------------------------------------------------------------------------
%  10. Thesis-use checklist
% -------------------------------------------------------------------------
write_thesis_use_checklist(outDir);

fprintf('\nExaminer-ready post-processing complete.\n');
fprintf('Use outputs in: %s\n', outDir);
fprintf('Use figures in: %s\n\n', figDir);

%% ========================================================================
% Local helper functions
% ========================================================================

function Term = write_terminology_mapping(P, outDir)
    rawNames = {'fixed'; 'limited'; 'demand_proportional'; 'excess'};
    finalNames = { ...
        'Fixed Equal Window Allocation'; ...
        'Fixed-Cycle Limited Service DBA'; ...
        'Fixed-Cycle Demand-Proportional / Gated-Inspired Service'; ...
        'Excess Bandwidth Redistribution DBA'};
    thesisNotes = { ...
        'Baseline. Grants equal scheduled windows each cycle; unused scheduled capacity is counted as waste.'; ...
        'Fixed-cycle cap-based service rule inspired by limited service discipline. Not full IPACT.'; ...
        'Demand-based service inside a fixed cycle. Not full IPACT-Gated because cycle length does not float.'; ...
        'Redistributes unused fixed-cycle bandwidth from underloaded ONUs to overloaded ONUs.'};
    Term = table(rawNames, finalNames, thesisNotes, ...
        'VariableNames', {'rawCodeName','finalThesisName','note'});
    writetable(Term, fullfile(outDir, '01_algorithm_terminology_mapping.csv'));

    fid = fopen(fullfile(outDir, 'terminology_replacement_note.txt'), 'w');
    fprintf(fid, 'Terminology correction for thesis\n');
    fprintf(fid, '=================================\n\n');
    fprintf(fid, 'Do NOT describe this simulator as full IPACT.\n');
    fprintf(fid, 'Use "fixed-cycle MPCP-inspired DBA" throughout the thesis.\n\n');
    fprintf(fid, 'Replace old wording:\n');
    fprintf(fid, '  IPACT-Limited  -> Fixed-Cycle Limited Service DBA\n');
    fprintf(fid, '  IPACT-Gated    -> Fixed-Cycle Demand-Proportional / Gated-Inspired Service\n\n');
    fprintf(fid, 'Reason: the implemented model has a fixed 2 ms cycle and does not implement interleaved polling or adaptive/floating cycle length.\n');
    fclose(fid);
end

function write_literature_positioning_and_limitations(P, outDir)
    fid = fopen(fullfile(outDir, '13_literature_positioning_and_limitations.txt'), 'w');
    fprintf(fid, 'Literature positioning and limitations\n');
    fprintf(fid, '=====================================\n\n');
    fprintf(fid, 'Positioning:\n');
    fprintf(fid, '- This thesis is a comparative fixed-cycle EPON DBA simulation study.\n');
    fprintf(fid, '- It does not claim a new EPON standard or full IPACT implementation.\n');
    fprintf(fid, '- IPACT and MPCP are used as literature background for OLT/ONU report-grant scheduling and service disciplines.\n');
    fprintf(fid, '- Excess redistribution is treated as a known adaptive grant-sizing idea.\n');
    fprintf(fid, '- Alpha-tuned redistribution, if included, is a sensitivity study, not a new formal alpha-fair optimizer.\n\n');
    fprintf(fid, 'Limitations:\n');
    fprintf(fid, '- Fixed cycle length: %.3f us.\n', P.T_cycle_us);
    fprintf(fid, '- Poisson packet arrivals only in the main results.\n');
    fprintf(fid, '- One asymmetric traffic pattern only: heavy, medium, and light ONU groups.\n');
    fprintf(fid, '- Fixed packet transmission time: %.3f us.\n', P.T_pkt_us);
    fprintf(fid, '- Fixed RTT: %.3f us.\n', P.RTT_us);
    fprintf(fid, '- Ideal channel: no physical-layer errors, no downstream traffic, no finite-buffer packet loss.\n');
    fprintf(fid, '- DBA computation time and REPORT message overhead are not separately modeled beyond the one-cycle report-grant offset.\n');
    fprintf(fid, '- The results should be interpreted as fixed-cycle DBA behavior, not as full adaptive-cycle IPACT behavior.\n\n');
    fprintf(fid, 'Recommended thesis claim:\n');
    fprintf(fid, 'This work quantifies delay, utilization, wasted bandwidth, fairness, and queue-stability behavior of fixed-cycle EPON DBA service rules under symmetric and asymmetric demand.\n');
    fclose(fid);
end

function write_reproducibility_manifest(P, outDir, rawResults)
    fid = fopen(fullfile(outDir, '14_reproducibility_manifest.txt'), 'w');
    fprintf(fid, 'Reproducibility manifest\n');
    fprintf(fid, '========================\n\n');
    fprintf(fid, 'Preserve the following files/folders:\n');
    fprintf(fid, '- summary_results.csv\n');
    fprintf(fid, '- raw_results_v73.mat if available\n');
    fprintf(fid, '- params_epon.m\n');
    fprintf(fid, '- main_epon.m\n');
    fprintf(fid, '- run_epon_simulator.m\n');
    fprintf(fid, '- plot_results.m\n');
    fprintf(fid, '- postprocess_examiner_ready.m\n');
    fprintf(fid, '- replay_alpha_fair_from_raw.m if alpha sensitivity is included\n');
    fprintf(fid, '- results/figures/\n');
    fprintf(fid, '- results/examiner_ready/\n\n');
    fprintf(fid, 'Random seeds used: %s\n', mat2str(P.seeds));
    fprintf(fid, 'Number of raw result entries: %d\n', numel(rawResults));
    fprintf(fid, 'Load values: %s\n', mat2str(P.load_values));
    fprintf(fid, 'Algorithms in raw code: %s\n', strjoin(P.algorithms, ', '));
    fprintf(fid, 'Traffic cases: %s\n', strjoin(P.traffic_cases, ', '));
    fprintf(fid, '\nLarge file note: if rawResults exceeds 2 GB, save using:\n');
    fprintf(fid, "save('results/raw_results_v73.mat','rawResults','summaries','P','-v7.3');\n");
    fclose(fid);
end

function write_parameter_table(P, outDir)
    rows = {};
    add('Number of ONUs','N', P.N, '', 'Number of ONUs in the EPON upstream model.');
    add('Cycle time','T_cycle_us', P.T_cycle_us, 'us', 'Fixed upstream polling cycle.');
    add('Guard time','T_guard_us', P.T_guard_us, 'us', 'Guard interval between upstream ONU windows.');
    add('Available data window','T_data_us', P.T_data_us, 'us', 'T_cycle - N*T_guard.');
    add('Maximum window per ONU','W_max_us', P.W_max_us, 'us', 'Equal per-ONU cap for fixed/limited rules.');
    add('Packet time','T_pkt_us', P.T_pkt_us, 'us', 'Packet transmission time used for service calculation.');
    if isfield(P,'packet_bits'), add('Packet size','packet_bits', P.packet_bits, 'bits', 'Packet size used for throughput conversion.'); end
    add('Round-trip delay','RTT_us', P.RTT_us, 'us', 'Fixed propagation delay added to packet delay.');
    add('Total cycles','num_cycles', P.num_cycles, 'cycles', 'Cycles simulated per run.');
    add('Warm-up cycles','warmup_cycles', P.warmup_cycles, 'cycles', 'Initial transient interval excluded from metrics.');
    add('Offered load range','load_values', mat2str(P.load_values), '', 'Offered load values.');
    add('Seeds','seeds', mat2str(P.seeds), '', 'Independent random seeds.');
    add('Algorithms','algorithms', strjoin(P.algorithms, ', '), '', 'Raw code algorithm identifiers.');
    add('Traffic cases','traffic_cases', strjoin(P.traffic_cases, ', '), '', 'Symmetric and asymmetric traffic cases.');

    Param = cell2table(rows, 'VariableNames', {'parameter','symbol_or_field','value','unit','note'});
    writetable(Param, fullfile(outDir, '02_simulation_parameter_table.csv'));

    function add(parameter, symbol, value, unit, note)
        if isnumeric(value)
            v = mat2str(value);
        else
            v = char(value);
        end
        rows(end+1,:) = {parameter, symbol, v, unit, note}; %#ok<AGROW>
    end
end

function write_metric_definitions(P, outDir)
    fid = fopen(fullfile(outDir, '03_metric_definitions.txt'), 'w');
    fprintf(fid, 'Metric definitions\n');
    fprintf(fid, '==================\n\n');
    fprintf(fid, 'avgDelay_ms: Mean packet delay after warm-up. Delay includes one-cycle report-grant offset and RTT.\n');
    fprintf(fid, 'p95Delay_ms: 95th percentile packet delay. A mean can exceed p95 when a small tail above the 95th percentile is large.\n');
    fprintf(fid, 'p99Delay_ms: 99th percentile packet delay, added to show tail behavior hidden by p95.\n');
    fprintf(fid, 'maxDelay_ms: Maximum observed packet delay.\n');
    fprintf(fid, 'throughput_Mbps: Average served packets/cycle converted to Mbps.\n');
    fprintf(fid, 'actualUtil: Used transmission time / available data window.\n');
    fprintf(fid, 'scheduledUtil: Granted/scheduled transmission time / available data window.\n');
    fprintf(fid, 'wasted_us: Scheduled grant time not used because ONU queue contains fewer packets than the grant allows.\n');
    fprintf(fid, 'wastedPctOfDataWindow: 100*wasted_us/T_data_us.\n');
    fprintf(fid, 'fairness: Demand-normalized Jain fairness using satisfaction_i = served_i/max(demand_i,1).\n');
    fprintf(fid, 'growthRatio: Mean total queue length in final third divided by mean total queue length in first third after warm-up.\n');
    fprintf(fid, 'is_saturated: 1 if growthRatio > 2, otherwise 0.\n\n');
    fprintf(fid, 'Low-load delay floor = T_cycle + RTT = %.3f us = %.3f ms.\n', ...
        P.T_cycle_us + P.RTT_us, (P.T_cycle_us + P.RTT_us)/1000);
    fclose(fid);
end

function write_threshold_derivation(P, outDir)
    if P.N == 16
        w = [0.10 0.10 0.10 0.10, 0.05 0.05 0.05 0.05 0.05 0.05, ...
             0.0167 0.0167 0.0167 0.0167 0.0167 0.0167];
    else
        w = ones(1,P.N);
    end
    w = w / sum(w);
    heavyShare = max(w);
    capacityPackets = P.T_data_us / P.T_pkt_us;
    serviceCapPackets = floor(P.W_max_us / P.T_pkt_us);
    rhoThreshold = serviceCapPackets / (capacityPackets * heavyShare);

    fid = fopen(fullfile(outDir, '12_asymmetric_threshold_derivation.txt'), 'w');
    fprintf(fid, 'Asymmetric stability threshold derivation\n');
    fprintf(fid, '========================================\n\n');
    fprintf(fid, 'For fixed and limited service, each ONU is capped at W_max per cycle.\n');
    fprintf(fid, 'Available packet capacity per cycle = T_data/T_pkt = %.6f packets/cycle.\n', capacityPackets);
    fprintf(fid, 'Per-ONU service cap = floor(W_max/T_pkt) = %d packets/cycle.\n', serviceCapPackets);
    fprintf(fid, 'Normalized heavy ONU share = %.6f.\n', heavyShare);
    fprintf(fid, 'Heavy ONU arrival rate = rho * %.6f * %.6f = %.6f*rho packets/cycle.\n', ...
        capacityPackets, heavyShare, capacityPackets*heavyShare);
    fprintf(fid, 'Instability condition: lambda_heavy > service_cap.\n');
    fprintf(fid, 'rho_threshold = %d / (%.6f * %.6f) = %.6f.\n\n', ...
        serviceCapPackets, capacityPackets, heavyShare, rhoThreshold);
    fprintf(fid, 'Thus fixed/limited collapse is expected for rho above approximately %.3f,\n', rhoThreshold);
    fprintf(fid, 'which explains the observed transition between rho=0.4 and rho=0.5 in the asymmetric case.\n');
    fclose(fid);
end

function V = build_validation_checks(rawResults, P)
    rows = {};
    delayFloor_ms = (P.T_cycle_us + P.RTT_us)/1000;
    for i = 1:numel(rawResults)
        r = get_raw(rawResults, i);
        minDelay_ms = min_or_nan(r.delay_all_us(:)/1000);
        maxActualUtil = max_or_nan(r.actual_utilization_log(:));
        maxScheduledUtil = max_or_nan(r.scheduled_utilization_log(:));
        minQueue = min_or_nan(r.queue_log(:));
        fair = r.jain_satisfaction_fairness;
        capOK = maxScheduledUtil <= 1 + 1e-9;
        utilOK = maxActualUtil <= 1 + 1e-9;
        queueOK = minQueue >= -1e-9;
        fairOK = isnan(fair) || (fair >= -1e-9 && fair <= 1 + 1e-9);
        delayFloorOK = isnan(minDelay_ms) || (minDelay_ms >= delayFloor_ms - 1e-9);
        rows(end+1,:) = {r.traffic_case, r.algorithm_name, r.rho, r.seed, ...
            delayFloor_ms, minDelay_ms, delayFloorOK, maxActualUtil, utilOK, ...
            maxScheduledUtil, capOK, minQueue, queueOK, fair, fairOK, ...
            r.queue_growth_ratio, r.is_saturated}; %#ok<AGROW>
    end
    V = cell2table(rows, 'VariableNames', {'traffic','algorithm','rho','seed', ...
        'expectedDelayFloor_ms','minObservedDelay_ms','delayFloorOK', ...
        'maxActualUtil','actualUtilOK','maxScheduledUtil','scheduledUtilOK', ...
        'minQueue','queueNonnegativeOK','fairness','fairnessBoundOK', ...
        'queueGrowthRatio','isSaturated'});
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
                schedUtil = NaN(n,1); fair = NaN(n,1); qgr = NaN(n,1);
                avgQ = NaN(n,1); wasted = NaN(n,1);

                for k = 1:n
                    res = get_raw(rawResults, idx(k));
                    d_ms = res.delay_all_us(:)/1000;
                    avgDelay(k) = res.avg_delay_us/1000;
                    p95Delay(k) = res.p95_delay_us/1000;
                    p99Delay(k) = percentile_local(d_ms, 99);
                    maxDelay(k) = max_or_nan(d_ms);
                    thr(k) = res.avg_throughput_Mbps;
                    util(k) = res.avg_actual_utilization;
                    schedUtil(k) = res.avg_scheduled_utilization;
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
                add_metric('scheduledUtil', schedUtil);
                add_metric('fairness', fair);
                add_metric('growthRatio', qgr);
                add_metric('avgQueue', avgQ);
                add_metric('wasted_us', wasted);
            end
        end
    end

    Stats = cell2table(rows, 'VariableNames', ...
        {'traffic','algorithm','rho','metric','nSeeds','mean','std','ci95_halfWidth','ci95_low','ci95_high'});

    function add_metric(metricName, x)
        [m, s, half, lo, hi, nValid] = mean_ci95(x);
        rows(end+1,:) = {traffic, alg, rho, metricName, nValid, m, s, half, lo, hi}; %#ok<AGROW>
    end
end

function Tail = find_mean_gt_p95_cases(Stats)
    rows = {};
    keys = unique(Stats(:,{'traffic','algorithm','rho'}), 'rows');
    for i = 1:height(keys)
        traffic = keys.traffic{i}; alg = keys.algorithm{i}; rho = keys.rho(i);
        idxMean = strcmp(Stats.traffic, traffic) & strcmp(Stats.algorithm, alg) & ...
            abs(Stats.rho-rho)<1e-9 & strcmp(Stats.metric,'avgDelay_ms');
        idxP95 = strcmp(Stats.traffic, traffic) & strcmp(Stats.algorithm, alg) & ...
            abs(Stats.rho-rho)<1e-9 & strcmp(Stats.metric,'p95Delay_ms');
        idxP99 = strcmp(Stats.traffic, traffic) & strcmp(Stats.algorithm, alg) & ...
            abs(Stats.rho-rho)<1e-9 & strcmp(Stats.metric,'p99Delay_ms');
        idxMax = strcmp(Stats.traffic, traffic) & strcmp(Stats.algorithm, alg) & ...
            abs(Stats.rho-rho)<1e-9 & strcmp(Stats.metric,'maxDelay_ms');
        if any(idxMean) && any(idxP95)
            meanVal = Stats.mean(idxMean);
            p95Val = Stats.mean(idxP95);
            if meanVal > p95Val + 1e-9
                p99Val = NaN; maxVal = NaN;
                if any(idxP99), p99Val = Stats.mean(idxP99); end
                if any(idxMax), maxVal = Stats.mean(idxMax); end
                rows(end+1,:) = {traffic, alg, rho, meanVal, p95Val, p99Val, maxVal, ...
                    'Mean > p95 means more than 95% of packets are near the delay floor, but a small tail raises the mean.'}; %#ok<AGROW>
            end
        end
    end
    if isempty(rows)
        Tail = table();
    else
        Tail = cell2table(rows, 'VariableNames', {'traffic','algorithm','rho','avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms','interpretation'});
    end
end

function plot_ci_main_metrics(Stats, P, figDir)
    metrics = {'avgDelay_ms','p99Delay_ms','throughput_Mbps','actualUtil','fairness','growthRatio'};
    ylabels = {'Average delay (ms)','99th percentile delay (ms)','Throughput (Mbps)', ...
               'Actual utilization','Demand-normalized Jain fairness','Queue growth ratio'};
    for tc = 1:numel(P.traffic_cases)
        traffic = P.traffic_cases{tc};
        for m = 1:numel(metrics)
            metric = metrics{m};
            figure('Visible','off'); hold on; grid on;
            for a = 1:numel(P.algorithms)
                alg = P.algorithms{a};
                idx = strcmp(Stats.traffic, traffic) & strcmp(Stats.algorithm, alg) & strcmp(Stats.metric, metric);
                if ~any(idx), continue; end
                S = Stats(idx,:);
                [rhoSorted, order] = sort(S.rho);
                mu = S.mean(order);
                ci = S.ci95_halfWidth(order);
                errorbar(rhoSorted, mu, ci, '-o', 'LineWidth', 1.2, 'DisplayName', final_alg_label(alg));
            end
            xlabel('Offered load \rho');
            ylabel(ylabels{m});
            title(sprintf('%s with 95%% CI - %s Traffic', ylabels{m}, traffic));
            legend('Location','best');
            saveas(gcf, fullfile(figDir, sprintf('ci_%s_%s.png', safe_name(metric), safe_name(traffic))));
            close(gcf);
        end
    end
end

function plot_delay_cdf_set(rawResults, P, figDir, outDir)
    targets = { ...
        'asymmetric', 0.5; ...
        'asymmetric', 0.9; ...
        'symmetric', 0.9};
    for t = 1:size(targets,1)
        traffic = targets{t,1}; rho = targets{t,2};
        cdfRows = {};
        figure('Visible','off'); hold on; grid on;
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            d = collect_delays_sampled(rawResults, traffic, alg, rho, 300000);
            if isempty(d), continue; end
            [x, f] = ecdf_manual(d);
            [x2, f2] = thin_xy(x, f, 3000);
            plot(x2, f2, 'LineWidth', 1.5, 'DisplayName', final_alg_label(alg));
            for j = 1:numel(x2)
                cdfRows(end+1,:) = {traffic, alg, rho, x2(j), f2(j)}; %#ok<AGROW>
            end
        end
        xlabel('Packet delay (ms)');
        ylabel('Empirical CDF');
        title(sprintf('Packet Delay CDF: %s Traffic, \\rho = %.1f', traffic, rho));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('packet_delay_cdf_%s_rho_%s.png', safe_name(traffic), rho_name(rho))));
        close(gcf);

        if ~isempty(cdfRows)
            C = cell2table(cdfRows, 'VariableNames', {'traffic','algorithm','rho','delay_ms','cdf'});
            writetable(C, fullfile(outDir, sprintf('cdf_data_%s_rho_%s.csv', safe_name(traffic), rho_name(rho))));
        end
    end
end

function plot_queue_traces(rawResults, P, figDir)
    traffic = 'asymmetric';
    rhos = [0.4 0.5 0.9];
    seedPreferred = P.seeds(1);
    for rr = 1:numel(rhos)
        rho = rhos(rr);
        figure('Visible','off'); hold on; grid on;
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            idx = find_results(rawResults, traffic, alg, rho, seedPreferred);
            if isempty(idx), continue; end
            res = get_raw(rawResults, idx(1));
            totalQ = sum(res.queue_log, 2);
            n = numel(totalQ);
            lastN = min(3000, n);
            x = (n-lastN+1:n) + P.warmup_cycles;
            plot(x, totalQ(n-lastN+1:n), 'LineWidth', 1.2, 'DisplayName', final_alg_label(alg));
        end
        xlabel('Cycle number');
        ylabel('Total queue length (packets)');
        title(sprintf('Queue Evolution: Asymmetric Traffic, \\rho = %.1f', rho));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('queue_evolution_asymmetric_rho_%s.png', rho_name(rho))));
        close(gcf);
    end

    % Heavy ONU trace near predicted collapse threshold.
    rho = 0.5;
    selectedAlgs = {'fixed','limited','excess'};
    figure('Visible','off'); hold on; grid on;
    for a = 1:numel(selectedAlgs)
        alg = selectedAlgs{a};
        idx = find_results(rawResults, traffic, alg, rho, seedPreferred);
        if isempty(idx), continue; end
        res = get_raw(rawResults, idx(1));
        q1 = res.queue_log(:,1);
        n = numel(q1);
        lastN = min(3000, n);
        x = (n-lastN+1:n) + P.warmup_cycles;
        plot(x, q1(n-lastN+1:n), 'LineWidth', 1.4, 'DisplayName', final_alg_label(alg));
    end
    xlabel('Cycle number');
    ylabel('ONU 1 queue length (packets)');
    title('Heavy ONU Queue Trace near Collapse Threshold (Asymmetric, \rho = 0.5)');
    legend('Location','best');
    saveas(gcf, fullfile(figDir, 'heavy_onu_queue_trace_asymmetric_rho_0p5.png'));
    close(gcf);
end

function PerOnu = build_per_onu_delay_stats(rawResults, P)
    rows = {};
    targetRhos = intersect_near(P.load_values, [0.4 0.5 0.9]);
    if isempty(targetRhos), targetRhos = P.load_values; end
    traffic = 'asymmetric';
    for rr = 1:numel(targetRhos)
        rho = targetRhos(rr);
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            idx = find_results(rawResults, traffic, alg, rho);
            if isempty(idx), continue; end
            for onu = 1:P.N
                delays = [];
                for k = 1:numel(idx)
                    res = get_raw(rawResults, idx(k));
                    if isfield(res,'delay_per_onu_us') && onu <= numel(res.delay_per_onu_us) && ~isempty(res.delay_per_onu_us{onu})
                        delays = [delays; res.delay_per_onu_us{onu}(:)/1000]; %#ok<AGROW>
                    end
                end
                group = onu_group(P.N, onu);
                rows(end+1,:) = {traffic, alg, final_alg_label(alg), rho, onu, group, numel(delays), ...
                    mean_or_nan(delays), percentile_local(delays,95), percentile_local(delays,99), max_or_nan(delays)}; %#ok<AGROW>
            end
        end
    end
    PerOnu = cell2table(rows, 'VariableNames', ...
        {'traffic','algorithm','algorithmLabel','rho','onu','group','nPackets','avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms'});
end

function GroupDelay = build_group_delay_table(PerOnu)
    if isempty(PerOnu), GroupDelay = table(); return; end
    keys = unique(PerOnu(:,{'traffic','algorithm','algorithmLabel','rho','group'}),'rows');
    rows = {};
    for i = 1:height(keys)
        idx = strcmp(PerOnu.traffic, keys.traffic{i}) & strcmp(PerOnu.algorithm, keys.algorithm{i}) & ...
              abs(PerOnu.rho-keys.rho(i))<1e-9 & strcmp(PerOnu.group, keys.group{i});
        rows(end+1,:) = {keys.traffic{i}, keys.algorithm{i}, keys.algorithmLabel{i}, keys.rho(i), keys.group{i}, ...
            mean_or_nan(PerOnu.avgDelay_ms(idx)), mean_or_nan(PerOnu.p95Delay_ms(idx)), ...
            mean_or_nan(PerOnu.p99Delay_ms(idx)), max_or_nan(PerOnu.maxDelay_ms(idx))}; %#ok<AGROW>
    end
    GroupDelay = cell2table(rows, 'VariableNames', {'traffic','algorithm','algorithmLabel','rho','group', ...
        'avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms'});
end

function plot_per_onu_delay_bars(PerOnu, P, figDir)
    if isempty(PerOnu), return; end
    targetRhos = unique(PerOnu.rho);
    for rr = 1:numel(targetRhos)
        rho = targetRhos(rr);
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            idx = abs(PerOnu.rho-rho)<1e-9 & strcmp(PerOnu.algorithm, alg);
            if ~any(idx), continue; end
            S = PerOnu(idx,:);
            figure('Visible','off');
            bar(S.onu, S.avgDelay_ms);
            grid on;
            xlabel('ONU number');
            ylabel('Average packet delay (ms)');
            title(sprintf('Per-ONU Average Delay: %s, \\rho = %.1f', final_alg_label(alg), rho));
            saveas(gcf, fullfile(figDir, sprintf('per_onu_avg_delay_%s_rho_%s.png', safe_name(alg), rho_name(rho))));
            close(gcf);
        end
    end
end

function plot_group_delay(GroupDelay, P, figDir)
    if isempty(GroupDelay), return; end
    targetRhos = unique(GroupDelay.rho);
    groups = {'heavy','medium','light'};
    for rr = 1:numel(targetRhos)
        rho = targetRhos(rr);
        for a = 1:numel(P.algorithms)
            alg = P.algorithms{a};
            vals = NaN(1,numel(groups));
            for g = 1:numel(groups)
                idx = abs(GroupDelay.rho-rho)<1e-9 & strcmp(GroupDelay.algorithm, alg) & strcmp(GroupDelay.group, groups{g});
                if any(idx), vals(g) = GroupDelay.avgDelay_ms(find(idx,1)); end
            end
            figure('Visible','off');
            bar(vals);
            set(gca,'XTickLabel',groups);
            grid on;
            ylabel('Average packet delay (ms)');
            title(sprintf('Heavy/Medium/Light Delay: %s, \\rho=%.1f', final_alg_label(alg), rho));
            saveas(gcf, fullfile(figDir, sprintf('group_delay_%s_rho_%s.png', safe_name(alg), rho_name(rho))));
            close(gcf);
        end
    end
end

function W = build_wasted_bandwidth_table(T, P)
    W = T;
    if any(strcmp(W.Properties.VariableNames,'wasted_us'))
        W.wastedPctOfDataWindow = 100 * W.wasted_us / P.T_data_us;
        W.wastedPctOfCycle = 100 * W.wasted_us / P.T_cycle_us;
    end
    if any(strcmp(W.Properties.VariableNames,'alg'))
        labels = cell(height(W),1);
        for i = 1:height(W), labels{i} = final_alg_label(W.alg{i}); end
        W.algorithmLabel = labels;
    end
end

function plot_wasted_percent(W, figDir)
    if ~any(strcmp(W.Properties.VariableNames,'wastedPctOfDataWindow')), return; end
    trafficCases = unique(W.traffic, 'stable');
    algs = unique(W.alg, 'stable');
    for tc = 1:numel(trafficCases)
        traffic = trafficCases{tc};
        figure('Visible','off'); hold on; grid on;
        for a = 1:numel(algs)
            alg = algs{a};
            idx = strcmp(W.traffic, traffic) & strcmp(W.alg, alg);
            plot(W.rho(idx), W.wastedPctOfDataWindow(idx), '-o', 'LineWidth', 1.4, 'DisplayName', final_alg_label(alg));
        end
        xlabel('Offered load \rho');
        ylabel('Wasted bandwidth (% of data window)');
        title(sprintf('Wasted Scheduled Bandwidth - %s Traffic', traffic));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('wasted_bandwidth_percent_%s.png', safe_name(traffic))));
        close(gcf);
    end
end

function Gains = build_gain_table(T)
    rows = {};
    needed = {'traffic','alg','rho','avgDelay_ms','p95Delay_ms','throughput_Mbps','actualUtil','fairness','avgQueue','growthRatio'};
    for k = 1:numel(needed)
        if ~any(strcmp(T.Properties.VariableNames, needed{k}))
            Gains = table(); return;
        end
    end
    targets = {'demand_proportional','excess'};
    rhos = unique(T.rho);
    for rr = 1:numel(rhos)
        rho = rhos(rr);
        for tc = 1:numel(unique(T.traffic,'stable'))
            trafficCases = unique(T.traffic,'stable');
            traffic = trafficCases{tc};
            baseIdx = strcmp(T.traffic,traffic) & strcmp(T.alg,'limited') & abs(T.rho-rho)<1e-9;
            if ~any(baseIdx), continue; end
            B = T(baseIdx,:);
            for t = 1:numel(targets)
                alg = targets{t};
                idx = strcmp(T.traffic,traffic) & strcmp(T.alg,alg) & abs(T.rho-rho)<1e-9;
                if ~any(idx), continue; end
                A = T(idx,:);
                rows(end+1,:) = {traffic, rho, 'limited', alg, final_alg_label(alg), ...
                    B.avgDelay_ms(1), A.avgDelay_ms(1), pct_reduction(B.avgDelay_ms(1),A.avgDelay_ms(1)), ...
                    B.p95Delay_ms(1), A.p95Delay_ms(1), pct_reduction(B.p95Delay_ms(1),A.p95Delay_ms(1)), ...
                    B.throughput_Mbps(1), A.throughput_Mbps(1), pct_increase(B.throughput_Mbps(1),A.throughput_Mbps(1)), ...
                    B.actualUtil(1), A.actualUtil(1), pct_increase(B.actualUtil(1),A.actualUtil(1)), ...
                    B.avgQueue(1), A.avgQueue(1), pct_reduction(B.avgQueue(1),A.avgQueue(1)), ...
                    B.growthRatio(1), A.growthRatio(1)}; %#ok<AGROW>
            end
        end
    end
    Gains = cell2table(rows, 'VariableNames', {'traffic','rho','baselineAlg','comparisonAlg','comparisonLabel', ...
        'baselineAvgDelay_ms','comparisonAvgDelay_ms','avgDelayReduction_pct', ...
        'baselineP95Delay_ms','comparisonP95Delay_ms','p95DelayReduction_pct', ...
        'baselineThroughput_Mbps','comparisonThroughput_Mbps','throughputIncrease_pct', ...
        'baselineActualUtil','comparisonActualUtil','actualUtilIncrease_pct', ...
        'baselineAvgQueue','comparisonAvgQueue','avgQueueReduction_pct', ...
        'baselineGrowthRatio','comparisonGrowthRatio'});
end

function plot_gain_bars(Gains, figDir)
    if isempty(Gains), return; end
    idx = strcmp(Gains.traffic,'asymmetric') & abs(Gains.rho-0.9)<1e-9;
    if ~any(idx), return; end
    G = Gains(idx,:);
    figure('Visible','off');
    bar([G.avgDelayReduction_pct, G.throughputIncrease_pct, G.avgQueueReduction_pct]);
    grid on;
    set(gca,'XTickLabel',G.comparisonLabel);
    ylabel('Percentage gain vs Fixed-Cycle Limited Service');
    legend({'Avg delay reduction','Throughput increase','Avg queue reduction'},'Location','best');
    title('Key Gains under Asymmetric Traffic, \rho=0.9');
    saveas(gcf, fullfile(figDir, 'key_gains_vs_limited_asymmetric_rho_0p9.png'));
    close(gcf);
end

function Sim = build_similarity_table(T)
    rows = {};
    if ~all(ismember({'traffic','alg','rho','avgDelay_ms','throughput_Mbps','actualUtil','fairness','wasted_us'}, T.Properties.VariableNames))
        Sim = table(); return;
    end
    trafficCases = unique(T.traffic, 'stable');
    rhos = unique(T.rho);
    for tc = 1:numel(trafficCases)
        traffic = trafficCases{tc};
        for rr = 1:numel(rhos)
            rho = rhos(rr);
            i1 = strcmp(T.traffic,traffic) & strcmp(T.alg,'demand_proportional') & abs(T.rho-rho)<1e-9;
            i2 = strcmp(T.traffic,traffic) & strcmp(T.alg,'excess') & abs(T.rho-rho)<1e-9;
            if any(i1) && any(i2)
                A = T(i1,:); B = T(i2,:);
                rows(end+1,:) = {traffic, rho, ...
                    abs(A.avgDelay_ms(1)-B.avgDelay_ms(1)), ...
                    abs(A.throughput_Mbps(1)-B.throughput_Mbps(1)), ...
                    abs(A.actualUtil(1)-B.actualUtil(1)), ...
                    abs(A.fairness(1)-B.fairness(1)), ...
                    abs(A.wasted_us(1)-B.wasted_us(1)), ...
                    'Small differences indicate both schemes are adaptive demand-based rules in the fixed-cycle model.'}; %#ok<AGROW>
            end
        end
    end
    Sim = cell2table(rows, 'VariableNames', {'traffic','rho','absDiffAvgDelay_ms','absDiffThroughput_Mbps', ...
        'absDiffActualUtil','absDiffFairness','absDiffWasted_us','interpretation'});
end

function plot_alpha_sensitivity(A, figDir)
    if ~all(ismember({'traffic_case','rho','alpha','avgDelay_ms_mean','fairness_mean','growthRatio_mean','p99Delay_ms_mean'}, A.Properties.VariableNames))
        return;
    end
    traffic = 'asymmetric';
    targetRhos = unique(A.rho(strcmp(A.traffic_case, traffic)));
    if isempty(targetRhos), return; end

    metrics = {'avgDelay_ms_mean','p99Delay_ms_mean','fairness_mean','growthRatio_mean'};
    ylabels = {'Average delay (ms)','99th percentile delay (ms)','Demand-normalized fairness','Queue growth ratio'};
    for m = 1:numel(metrics)
        figure('Visible','off'); hold on; grid on;
        for rr = 1:numel(targetRhos)
            rho = targetRhos(rr);
            idx = strcmp(A.traffic_case,traffic) & abs(A.rho-rho)<1e-9;
            if ~any(idx), continue; end
            S = A(idx,:);
            [alphaSorted, order] = sort(S.alpha);
            plot(alphaSorted, S.(metrics{m})(order), '-o', 'LineWidth', 1.3, 'DisplayName', sprintf('\\rho=%.1f', rho));
        end
        xlabel('\alpha');
        ylabel(ylabels{m});
        title(sprintf('Alpha Sensitivity: %s', ylabels{m}));
        legend('Location','best');
        saveas(gcf, fullfile(figDir, sprintf('alpha_sensitivity_%s.png', safe_name(metrics{m}))));
        close(gcf);
    end
end

function write_alpha_sensitivity_notes(outDir)
    fid = fopen(fullfile(outDir, 'alpha_sensitivity_positioning_note.txt'), 'w');
    fprintf(fid, 'Alpha sensitivity positioning note\n');
    fprintf(fid, '==================================\n\n');
    fprintf(fid, 'Alpha-tuned redistribution is included only as a sensitivity study.\n');
    fprintf(fid, 'It should not be presented as a new full EPON DBA protocol or a formal alpha-fair optimization algorithm.\n');
    fprintf(fid, 'Recommended wording: The alpha study examines whether excess-redistribution behavior is sensitive to the weighting between proportional-to-need sharing and equal sharing among overloaded ONUs.\n');
    fclose(fid);
end

function write_no_alpha_notes(outDir)
    fid = fopen(fullfile(outDir, 'alpha_sensitivity_positioning_note.txt'), 'w');
    fprintf(fid, 'Alpha sensitivity was not processed because alpha_replay_summary_with_ci.csv was not found.\n');
    fprintf(fid, 'This is optional. The primary thesis remains the four-algorithm comparison.\n');
    fclose(fid);
end

function write_thesis_use_checklist(outDir)
    fid = fopen(fullfile(outDir, 'thesis_use_checklist.txt'), 'w');
    fprintf(fid, 'Use these outputs in the thesis\n');
    fprintf(fid, '===============================\n\n');
    fprintf(fid, '1. Methodology: 01_algorithm_terminology_mapping.csv, 02_simulation_parameter_table.csv, 03_metric_definitions.txt\n');
    fprintf(fid, '2. Validation: 04_validation_checks.csv, 12_asymmetric_threshold_derivation.txt\n');
    fprintf(fid, '3. Statistics: 05_seed_level_stats_with_ci.csv and CI figures\n');
    fprintf(fid, '4. Tail delay: CDF figures and 06_delay_tail_cases_mean_gt_p95.csv\n');
    fprintf(fid, '5. Per-ONU analysis: 07_per_onu_delay_stats.csv and group delay figures\n');
    fprintf(fid, '6. Efficiency: 09_wasted_bandwidth_percent_table.csv and wasted bandwidth figure\n');
    fprintf(fid, '7. Quantified gains: 10_gain_table_against_limited.csv\n');
    fprintf(fid, '8. Similarity discussion: 11_demand_prop_vs_excess_similarity.csv\n');
    fprintf(fid, '9. Limitations: 13_literature_positioning_and_limitations.txt\n');
    fprintf(fid, '10. Reproducibility: 14_reproducibility_manifest.txt\n');
    fprintf(fid, '11. Alpha sensitivity: 15_alpha_sensitivity_summary.csv only if included as optional sensitivity study.\n');
    fclose(fid);
end

%% ----------------------------- utilities -------------------------------

function alphaFile = find_alpha_summary_file()
    candidates = { ...
        fullfile('results','alpha_replay','alpha_replay_summary_with_ci.csv'), ...
        fullfile('alpha_replay','alpha_replay_summary_with_ci.csv'), ...
        'alpha_replay_summary_with_ci.csv'};
    alphaFile = '';
    for i = 1:numel(candidates)
        if exist(candidates{i}, 'file')
            alphaFile = candidates{i};
            return;
        end
    end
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

function d = collect_delays_sampled(rawResults, traffic, alg, rho, maxSamples)
    idx = find_results(rawResults, traffic, alg, rho);
    d = [];
    if isempty(idx), return; end
    for k = 1:numel(idx)
        r = get_raw(rawResults, idx(k));
        dk = r.delay_all_us(:)/1000;
        d = [d; dk]; %#ok<AGROW>
    end
    if numel(d) > maxSamples
        % Deterministic thinning, no new randomness.
        ii = unique(round(linspace(1, numel(d), maxSamples)));
        d = d(ii);
    end
end

function [m, s, half, lo, hi, n] = mean_ci95(x)
    x = x(~isnan(x));
    n = numel(x);
    if n == 0
        m = NaN; s = NaN; half = NaN; lo = NaN; hi = NaN; return;
    end
    m = mean(x);
    if n == 1
        s = NaN; half = NaN; lo = NaN; hi = NaN; return;
    end
    s = std(x, 0);
    t = tcrit95(n-1);
    half = t * s / sqrt(n);
    lo = m - half;
    hi = m + half;
end

function t = tcrit95(df)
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

function [x, f] = ecdf_manual(data)
    data = sort(data(:));
    data = data(~isnan(data));
    n = numel(data);
    if n == 0
        x = []; f = []; return;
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

function y = mean_or_nan(x)
    x = x(~isnan(x));
    if isempty(x), y = NaN; else, y = mean(x); end
end

function y = max_or_nan(x)
    x = x(~isnan(x));
    if isempty(x), y = NaN; else, y = max(x); end
end

function y = min_or_nan(x)
    x = x(~isnan(x));
    if isempty(x), y = NaN; else, y = min(x); end
end

function p = pct_reduction(old, new)
    if old == 0 || isnan(old) || isnan(new), p = NaN; else, p = 100*(old-new)/old; end
end

function p = pct_increase(old, new)
    if old == 0 || isnan(old) || isnan(new), p = NaN; else, p = 100*(new-old)/old; end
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

function vals = intersect_near(a, b)
    vals = [];
    for i = 1:numel(b)
        if any(abs(a-b(i)) < 1e-9)
            vals(end+1) = b(i); %#ok<AGROW>
        end
    end
end

function label = final_alg_label(alg)
    switch char(alg)
        case 'fixed'
            label = 'Fixed Equal Window';
        case 'limited'
            label = 'Fixed-Cycle Limited';
        case 'demand_proportional'
            label = 'Fixed-Cycle Demand-Proportional';
        case 'excess'
            label = 'Excess Bandwidth Redistribution';
        otherwise
            label = char(alg);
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
