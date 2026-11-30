%EXAMINER_READY_ADD_MISSING_OUTPUTS
% Adds outputs that were present/planned in older post-processing but were
% missed when the workflow was consolidated into postprocess_examiner_ready.m.
%
% This script does NOT rerun the EPON simulator. It uses existing rawResults.
%
% Outputs written to results/examiner_ready/:
%   16_ml_ready_per_cycle_sampled.csv
%   16_ml_ready_dataset_note.txt
%   17_raw_queue_trace_selected_cases.csv
%   17_raw_queue_trace_note.txt
%   18_final_completeness_checklist.csv
%
% Use the ML-ready CSV only for appendix/future-work discussion, not as a
% main ML-based DBA claim.

clc;
fprintf('\n============================================================\n');
fprintf('Adding missing examiner-ready outputs: ML-ready and raw traces\n');
fprintf('No simulator rerun: using existing rawResults.\n');
fprintf('============================================================\n\n');

%% Load data if not already in workspace
if ~exist('rawResults','var') || isempty(rawResults)
    if exist(fullfile('results','raw_results_v73.mat'), 'file')
        fprintf('Loading results/raw_results_v73.mat ...\n');
        load(fullfile('results','raw_results_v73.mat'), 'rawResults', 'summaries', 'P');
    elseif exist(fullfile('results','raw_results.mat'), 'file')
        fprintf('Loading results/raw_results.mat ...\n');
        load(fullfile('results','raw_results.mat'), 'rawResults', 'summaries', 'P');
    else
        error('rawResults not found. Save/load results/raw_results_v73.mat first.');
    end
end

if ~exist('P','var')
    error('P parameter struct was not found.');
end

if ~isfield(P,'output_dir') || isempty(P.output_dir)
    P.output_dir = 'results';
end

outDir = fullfile(P.output_dir, 'examiner_ready');
if ~exist(outDir,'dir'), mkdir(outDir); end

%% User-tunable settings
sampleEveryML = 10;        % sample every 10 cycles from each run
sampleEveryTrace = 10;     % sample queue traces every 10 cycles
selectedTraceRhos = [0.4 0.5 0.9];
selectedSeed = 1;
selectedTraffic = 'asymmetric';
selectedAlgorithms = {'fixed','limited','demand_proportional','excess'};

%% 1. ML-ready sampled per-cycle dataset
ML = build_ml_ready_per_cycle_dataset(rawResults, P, sampleEveryML);
mlFile = fullfile(outDir, '16_ml_ready_per_cycle_sampled.csv');
writetable(ML, mlFile);
fprintf('Saved ML-ready sampled dataset: %s\n', mlFile);
fprintf('Rows: %d\n', height(ML));

write_ml_note(outDir, sampleEveryML, height(ML));

%% 2. Raw queue trace CSV for selected defense cases
Trace = build_selected_queue_trace(rawResults, selectedTraffic, selectedAlgorithms, selectedTraceRhos, selectedSeed, sampleEveryTrace);
traceFile = fullfile(outDir, '17_raw_queue_trace_selected_cases.csv');
writetable(Trace, traceFile);
fprintf('Saved selected raw queue traces: %s\n', traceFile);
fprintf('Rows: %d\n', height(Trace));

write_trace_note(outDir, selectedTraffic, selectedAlgorithms, selectedTraceRhos, selectedSeed, sampleEveryTrace);

%% 3. Final completeness checklist
Checklist = build_final_completeness_checklist(outDir, P);
checkFile = fullfile(outDir, '18_final_completeness_checklist.csv');
writetable(Checklist, checkFile);
fprintf('Saved completeness checklist: %s\n', checkFile);

fprintf('\nDone. Re-zip the results/examiner_ready folder after this script runs.\n\n');

%% =====================================================================
% Helper functions
% =====================================================================

function ML = build_ml_ready_per_cycle_dataset(rawResults, P, sampleEvery)
    rows = {};
    for idx = 1:numel(rawResults)
        r = get_raw(rawResults, idx);
        nCycles = size(r.queue_log, 1);
        sampleIdx = 1:sampleEvery:nCycles;
        for kk = 1:numel(sampleIdx)
            c = sampleIdx(kk);
            q = r.queue_log(c,:);
            d = r.demand_log(c,:);
            s = r.served_log(c,:);
            g = r.grant_log(c,:);

            [heavyQ, mediumQ, lightQ] = group_sums(q);
            [heavyD, mediumD, lightD] = group_sums(d);
            [heavyS, mediumS, lightS] = group_sums(s);

            cycleFair = cycle_satisfaction_fairness(s, d);

            rows(end+1,:) = { ... %#ok<AGROW>
                r.traffic_case, r.algorithm_name, final_alg_label(r.algorithm_name), r.rho, r.seed, c, ...
                sum(d), sum(s), sum(q), mean(q), max(q), ...
                heavyQ, mediumQ, lightQ, heavyD, mediumD, lightD, heavyS, mediumS, lightS, ...
                safe_get_vector(r, 'actual_utilization_log', c), ...
                safe_get_vector(r, 'scheduled_utilization_log', c), ...
                safe_get_vector(r, 'wasted_window_log', c), ...
                safe_get_vector(r, 'throughput_packets_log', c), ...
                sum(g), cycleFair, ...
                r.queue_growth_ratio, logical(r.is_saturated)};
        end
    end

    ML = cell2table(rows, 'VariableNames', { ...
        'traffic_case','algorithm','algorithmLabel','rho','seed','cycle_after_warmup', ...
        'totalDemand_packets','totalServed_packets','totalQueue_packets','avgQueue_perONU','maxQueue_ONU', ...
        'heavyQueue_packets','mediumQueue_packets','lightQueue_packets', ...
        'heavyDemand_packets','mediumDemand_packets','lightDemand_packets', ...
        'heavyServed_packets','mediumServed_packets','lightServed_packets', ...
        'actualUtil_cycle','scheduledUtil_cycle','wastedWindow_us_cycle','throughput_packets_cycle', ...
        'totalGrant_us_cycle','cycleSatisfactionFairness', ...
        'target_runQueueGrowthRatio','target_runSaturated'});
end

function Trace = build_selected_queue_trace(rawResults, traffic, algorithms, rhos, seed, sampleEvery)
    rows = {};
    for a = 1:numel(algorithms)
        alg = algorithms{a};
        for rr = 1:numel(rhos)
            rho = rhos(rr);
            idx = find_result(rawResults, traffic, alg, rho, seed);
            if isempty(idx), continue; end
            r = get_raw(rawResults, idx(1));
            nCycles = size(r.queue_log, 1);
            sampleIdx = 1:sampleEvery:nCycles;
            for kk = 1:numel(sampleIdx)
                c = sampleIdx(kk);
                q = r.queue_log(c,:);
                [heavyQ, mediumQ, lightQ] = group_sums(q);
                rows(end+1,:) = {traffic, alg, final_alg_label(alg), rho, seed, c, ... %#ok<AGROW>
                    sum(q), mean(q), max(q), heavyQ, mediumQ, lightQ, ...
                    safe_get_vector(r,'actual_utilization_log',c), ...
                    safe_get_vector(r,'wasted_window_log',c), ...
                    r.queue_growth_ratio, logical(r.is_saturated)};
            end
        end
    end
    Trace = cell2table(rows, 'VariableNames', { ...
        'traffic_case','algorithm','algorithmLabel','rho','seed','cycle_after_warmup', ...
        'totalQueue_packets','avgQueue_perONU','maxQueue_ONU', ...
        'heavyQueue_packets','mediumQueue_packets','lightQueue_packets', ...
        'actualUtil_cycle','wastedWindow_us_cycle','runQueueGrowthRatio','runSaturated'});
end

function write_ml_note(outDir, sampleEvery, nRows)
    fid = fopen(fullfile(outDir, '16_ml_ready_dataset_note.txt'), 'w');
    fprintf(fid, 'ML-ready dataset note\n');
    fprintf(fid, '=====================\n\n');
    fprintf(fid, 'File: 16_ml_ready_per_cycle_sampled.csv\n');
    fprintf(fid, 'Rows: %d\n', nRows);
    fprintf(fid, 'Sampling: one row every %d post-warmup cycles from each raw simulation run.\n\n', sampleEvery);
    fprintf(fid, 'Purpose:\n');
    fprintf(fid, 'This dataset is exported only for appendix/future-work discussion.\n');
    fprintf(fid, 'It can support future supervised learning tasks such as saturation detection, queue-growth prediction, or DBA scheme recommendation.\n\n');
    fprintf(fid, 'Important thesis wording:\n');
    fprintf(fid, 'Do NOT claim this thesis proposes an ML-based DBA algorithm.\n');
    fprintf(fid, 'Safe wording: The raw simulation logs were additionally organized into an ML-ready per-cycle dataset for possible future saturation-prediction studies.\n\n');
    fprintf(fid, 'Possible target columns:\n');
    fprintf(fid, '  target_runSaturated\n');
    fprintf(fid, '  target_runQueueGrowthRatio\n\n');
    fprintf(fid, 'Possible feature columns:\n');
    fprintf(fid, '  traffic_case, algorithm, rho, cycle queue/demand/served features, actualUtil_cycle, wastedWindow_us_cycle.\n');
    fclose(fid);
end

function write_trace_note(outDir, traffic, algorithms, rhos, seed, sampleEvery)
    fid = fopen(fullfile(outDir, '17_raw_queue_trace_note.txt'), 'w');
    fprintf(fid, 'Raw queue trace note\n');
    fprintf(fid, '====================\n\n');
    fprintf(fid, 'File: 17_raw_queue_trace_selected_cases.csv\n');
    fprintf(fid, 'Traffic case: %s\n', traffic);
    fprintf(fid, 'Seed: %d\n', seed);
    fprintf(fid, 'Rho values: %s\n', mat2str(rhos));
    fprintf(fid, 'Algorithms: %s\n', strjoin(algorithms, ', '));
    fprintf(fid, 'Sampling: every %d post-warmup cycles.\n\n', sampleEvery);
    fprintf(fid, 'Purpose:\n');
    fprintf(fid, 'This file allows the queue-evolution plots to be reproduced from CSV without reloading the large MAT-file.\n');
    fprintf(fid, 'Use it as backup evidence for the asymmetric collapse and stability discussion.\n');
    fclose(fid);
end

function Checklist = build_final_completeness_checklist(outDir, P)
    items = { ...
        '01_algorithm_terminology_mapping.csv', 'Terminology correction'; ...
        '02_simulation_parameter_table.csv', 'Simulation parameter table'; ...
        '03_metric_definitions.txt', 'Metric definitions'; ...
        '04_validation_checks.csv', 'Internal validation checks'; ...
        '05_seed_level_stats_with_ci.csv', 'Seed-level confidence intervals'; ...
        '06_delay_tail_cases_mean_gt_p95.csv', 'Mean greater than p95 explanation'; ...
        '07_per_onu_delay_stats.csv', 'Per-ONU delay statistics'; ...
        '08_group_delay_heavy_medium_light.csv', 'Heavy/medium/light delay summary'; ...
        '09_wasted_bandwidth_percent_table.csv', 'Wasted bandwidth percent table'; ...
        '10_gain_table_against_limited.csv', 'Quantified gains vs limited'; ...
        '11_demand_prop_vs_excess_similarity.csv', 'Demand-proportional vs excess similarity'; ...
        '12_asymmetric_threshold_derivation.txt', 'Theoretical threshold derivation'; ...
        '13_literature_positioning_and_limitations.txt', 'Limitations and positioning'; ...
        '14_reproducibility_manifest.txt', 'Reproducibility manifest'; ...
        '15_alpha_sensitivity_summary.csv', 'Alpha sensitivity summary'; ...
        '16_ml_ready_per_cycle_sampled.csv', 'ML-ready future-work dataset'; ...
        '16_ml_ready_dataset_note.txt', 'ML dataset note'; ...
        '17_raw_queue_trace_selected_cases.csv', 'Selected raw queue trace CSV'; ...
        '17_raw_queue_trace_note.txt', 'Raw queue trace note'; ...
        'cdf_data_asymmetric_rho_0p50.csv', 'CDF data at asymmetric rho 0.5'; ...
        'cdf_data_asymmetric_rho_0p90.csv', 'CDF data at asymmetric rho 0.9'; ...
        'thesis_use_checklist.txt', 'Thesis use checklist'};

    status = false(size(items,1),1);
    path = strings(size(items,1),1);
    for i = 1:size(items,1)
        f = fullfile(outDir, items{i,1});
        status(i) = exist(f,'file') == 2;
        path(i) = string(f);
    end

    Checklist = table(items(:,1), items(:,2), status, path, ...
        'VariableNames', {'expectedFile','purpose','exists','path'});

    % Add raw_results_v73 backup status as an extra row
    rawPath = fullfile(P.output_dir,'raw_results_v73.mat');
    extra = table({'raw_results_v73.mat'}, {'Large raw MATLAB backup for CDF/ML/trace reproducibility'}, exist(rawPath,'file')==2, string(rawPath), ...
        'VariableNames', {'expectedFile','purpose','exists','path'});
    Checklist = [Checklist; extra];
end

function [heavyVal, mediumVal, lightVal] = group_sums(x)
    if numel(x) < 16
        heavyVal = NaN; mediumVal = NaN; lightVal = NaN; return;
    end
    heavyVal = sum(x(1:4));
    mediumVal = sum(x(5:10));
    lightVal = sum(x(11:16));
end

function J = cycle_satisfaction_fairness(served, demand)
    served = double(served(:));
    demand = double(demand(:));
    sat = served ./ max(demand, 1);
    sat = min(max(sat, 0), 1);
    denom = numel(sat) * sum(sat.^2);
    if denom <= 0
        J = NaN;
    else
        J = (sum(sat)^2) / denom;
    end
end

function val = safe_get_vector(r, fieldName, idx)
    if isfield(r, fieldName)
        v = r.(fieldName);
        if numel(v) >= idx
            val = v(idx);
        else
            val = NaN;
        end
    else
        val = NaN;
    end
end

function idx = find_result(rawResults, traffic, alg, rho, seed)
    idx = [];
    for i = 1:numel(rawResults)
        r = get_raw(rawResults, i);
        if strcmp(r.traffic_case, traffic) && strcmp(r.algorithm_name, alg) && abs(r.rho-rho)<1e-9 && r.seed == seed
            idx(end+1) = i; %#ok<AGROW>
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

function label = final_alg_label(alg)
    switch alg
        case 'fixed'
            label = 'Fixed Equal Window Allocation';
        case 'limited'
            label = 'Fixed-Cycle Limited Service DBA';
        case 'demand_proportional'
            label = 'Fixed-Cycle Demand-Proportional Service';
        case 'excess'
            label = 'Excess Bandwidth Redistribution DBA';
        otherwise
            label = alg;
    end
end
