% replay_alpha_fair_from_raw.m
% Trace-driven alpha-tuned excess redistribution replay using existing rawResults.
%
% This script DOES NOT regenerate Poisson traffic and DOES NOT rerun main_epon.
% It reuses demand_log traces already saved in rawResults and replays queue evolution
% with an alpha-tuned excess redistribution rule:
%   alpha = 0   -> proportional-to-need excess sharing
%   alpha = 1   -> equal sharing among overloaded ONUs
%
% Outputs are saved under: results/alpha_replay/
%
% Requirements:
%   rawResults must be in the workspace, OR saved in results/raw_results_v73.mat,
%   OR saved in results/raw_results.mat.

clearvars -except rawResults summaries P
clc

fprintf('\nAlpha-fair trace-driven replay from existing rawResults\n');

% -------------------------------------------------------------------------
% Load rawResults if not already in workspace
% -------------------------------------------------------------------------
if ~exist('rawResults','var')
    if exist(fullfile('results','raw_results_v73.mat'),'file')
        fprintf('Loading results/raw_results_v73.mat ...\n');
        S = load(fullfile('results','raw_results_v73.mat'));
    elseif exist(fullfile('results','raw_results.mat'),'file')
        fprintf('Loading results/raw_results.mat ...\n');
        S = load(fullfile('results','raw_results.mat'));
    else
        error('Could not find rawResults in workspace or in results/raw_results_v73.mat / results/raw_results.mat');
    end
    rawResults = S.rawResults;
    if isfield(S,'summaries'), summaries = S.summaries; end %#ok<NASGU>
    if isfield(S,'P'), P = S.P; else, error('P parameter struct not found in MAT-file.'); end
else
    fprintf('Using rawResults already present in workspace.\n');
end

if ~exist('P','var')
    error('P parameter structure is required in workspace or MAT-file.');
end

% -------------------------------------------------------------------------
% Extract parameters robustly
% -------------------------------------------------------------------------
N          = get_param(P, {'N','num_onus'}, 16);
T_cycle_us = get_param(P, {'T_cycle_us','T_cycle'}, 2000);
T_guard_us = get_param(P, {'T_guard_us','T_guard'}, 5);
T_pkt_us   = get_param(P, {'T_pkt_us','T_pkt'}, 12.576);
T_data_us  = get_param(P, {'T_data_us','T_data'}, T_cycle_us - N*T_guard_us);
W_max_us   = get_param(P, {'W_max_us','W_max'}, T_data_us/N);
RTT_us     = get_param(P, {'RTT_us','RTT'}, 196);
R_up_Mbps  = 1000;  % for reporting throughput based on packet time/cycle model

alpha_values = [0 0.25 0.5 0.75 1];

outDir = fullfile('results','alpha_replay');
figDir = fullfile(outDir,'figures');
if ~exist(outDir,'dir'), mkdir(outDir); end
if ~exist(figDir,'dir'), mkdir(figDir); end

% -------------------------------------------------------------------------
% Choose one demand trace per traffic_case/rho/seed.
% Prefer the fixed-algorithm trace because it exists for all cases and the
% demand generation is independent of allocation rule.
% -------------------------------------------------------------------------
traceList = {};
keys = {};

for idx = 1:numel(rawResults)
    rr = rawResults{idx};
    if ~isfield(rr,'demand_log') || isempty(rr.demand_log)
        continue;
    end

    key = sprintf('%s|%.12g|%d', rr.traffic_case, rr.rho, rr.seed);
    existing = find(strcmp(keys, key), 1);

    if isempty(existing)
        keys{end+1} = key; %#ok<SAGROW>
        traceList{end+1} = rr; %#ok<SAGROW>
    else
        % Replace with fixed trace if available
        if isfield(rr,'algorithm_name') && strcmpi(rr.algorithm_name,'fixed')
            traceList{existing} = rr;
        end
    end
end

fprintf('Unique traffic traces found: %d\n', numel(traceList));
fprintf('Alpha values: %s\n', mat2str(alpha_values));

% -------------------------------------------------------------------------
% Replay all traces for all alpha values
% -------------------------------------------------------------------------
rows = {};
rowNum = 0;

for t = 1:numel(traceList)
    base = traceList{t};
    demand_log = base.demand_log;

    for a = 1:numel(alpha_values)
        alpha = alpha_values(a);
        res = replay_one_trace_alpha(demand_log, alpha, N, T_cycle_us, T_pkt_us, T_data_us, W_max_us, RTT_us);

        rowNum = rowNum + 1;
        rows(rowNum,:) = { ...
            string(base.traffic_case), ...
            base.rho, ...
            base.seed, ...
            alpha, ...
            res.avg_delay_us/1000, ...
            res.p95_delay_us/1000, ...
            res.p99_delay_us/1000, ...
            res.max_delay_us/1000, ...
            res.avg_throughput_Mbps, ...
            res.avg_actual_utilization, ...
            res.avg_wasted_window_us, ...
            res.avg_queue_length_total, ...
            res.queue_growth_ratio, ...
            res.is_saturated, ...
            res.jain_satisfaction_fairness ...
        }; %#ok<SAGROW>
    end

    if mod(t,10)==0 || t==numel(traceList)
        fprintf('Processed trace %d/%d\n', t, numel(traceList));
    end
end

alphaReplay = cell2table(rows, 'VariableNames', { ...
    'traffic_case','rho','seed','alpha','avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms', ...
    'throughput_Mbps','actualUtil','wasted_us','avgQueue','growthRatio','saturated','fairness'});

writetable(alphaReplay, fullfile(outDir,'alpha_replay_seed_level.csv'));

% -------------------------------------------------------------------------
% Aggregate over seeds with mean/std/CI
% -------------------------------------------------------------------------
alphaSummary = aggregate_alpha_results(alphaReplay);
writetable(alphaSummary, fullfile(outDir,'alpha_replay_summary_with_ci.csv'));

% -------------------------------------------------------------------------
% Make plots for asymmetric traffic only, because that is where alpha matters
% -------------------------------------------------------------------------
plot_alpha_metric(alphaSummary, 'asymmetric', 'avgDelay_ms_mean', 'Average delay (ms)', fullfile(figDir,'alpha_vs_avg_delay_asymmetric.png'));
plot_alpha_metric(alphaSummary, 'asymmetric', 'p99Delay_ms_mean', '99th percentile delay (ms)', fullfile(figDir,'alpha_vs_p99_delay_asymmetric.png'));
plot_alpha_metric(alphaSummary, 'asymmetric', 'fairness_mean', 'Demand-normalized Jain fairness', fullfile(figDir,'alpha_vs_fairness_asymmetric.png'));
plot_alpha_metric(alphaSummary, 'asymmetric', 'growthRatio_mean', 'Queue growth ratio', fullfile(figDir,'alpha_vs_queue_growth_asymmetric.png'));
plot_alpha_metric(alphaSummary, 'asymmetric', 'actualUtil_mean', 'Actual utilization', fullfile(figDir,'alpha_vs_actual_utilization_asymmetric.png'));

make_alpha_heatmap(alphaSummary, 'asymmetric', 'avgDelay_ms_mean', 'Average delay (ms)', fullfile(figDir,'heatmap_alpha_delay_asymmetric.png'));
make_alpha_heatmap(alphaSummary, 'asymmetric', 'growthRatio_mean', 'Queue growth ratio', fullfile(figDir,'heatmap_alpha_queue_growth_asymmetric.png'));
make_alpha_heatmap(alphaSummary, 'asymmetric', 'fairness_mean', 'Fairness', fullfile(figDir,'heatmap_alpha_fairness_asymmetric.png'));

% -------------------------------------------------------------------------
% Write notes for thesis wording
% -------------------------------------------------------------------------
fid = fopen(fullfile(outDir,'alpha_replay_notes.txt'),'w');
fprintf(fid, ['Alpha-tuned excess redistribution replay notes\n' ...
    '===============================================\n\n' ...
    'This analysis reuses demand_log traces already generated in rawResults.\n' ...
    'It is therefore a trace-driven counterfactual replay, not a new random traffic run.\n\n' ...
    'The replay tests alpha values [0, 0.25, 0.5, 0.75, 1].\n' ...
    'alpha = 0 means excess bandwidth is shared proportional to additional need.\n' ...
    'alpha = 1 means excess bandwidth is shared equally among overloaded ONUs.\n' ...
    'Intermediate alpha values interpolate between these two rules.\n\n' ...
    'This should be presented as a sensitivity study, not as a full new DBA protocol.\n' ...
    'Because rawResults stores demand_log after the original warmup period, the replay\n' ...
    'starts from an empty queue and excludes its own initial replay warmup portion.\n']);
fclose(fid);

fprintf('\nDone. Outputs saved in: %s\n', outDir);
fprintf('Main file: %s\n', fullfile(outDir,'alpha_replay_summary_with_ci.csv'));

% =========================================================================
% Local helper functions
% =========================================================================
function val = get_param(P, names, defaultVal)
    val = defaultVal;
    for k = 1:numel(names)
        if isfield(P, names{k})
            val = P.(names{k});
            return;
        end
    end
end

function result = replay_one_trace_alpha(demand_log, alpha, N, T_cycle_us, T_pkt_us, T_data_us, W_max_us, RTT_us)
    nCycles = size(demand_log,1);
    replay_warmup = min(500, max(0, floor(0.10*nCycles)));
    valid_cycles = (replay_warmup+1):nCycles;

    queue = cell(1,N);
    for i = 1:N, queue{i} = []; end
    reported_packets_prev = zeros(1,N);

    delay_all_us = [];
    delay_per_onu_us = cell(1,N);
    for i = 1:N, delay_per_onu_us{i} = []; end

    served_total = zeros(1,N);
    demand_total = zeros(1,N);

    throughput_packets_log = zeros(nCycles,1);
    actual_utilization_log = zeros(nCycles,1);
    wasted_window_log = zeros(nCycles,1);
    queue_log = zeros(nCycles,N);
    grant_log = zeros(nCycles,N);
    served_log = zeros(nCycles,N);

    for cycle = 1:nCycles
        request_window_prev = reported_packets_prev * T_pkt_us;
        grant_window = allocate_alpha_excess(request_window_prev, alpha, W_max_us, T_data_us, N);

        current_queue_packets = cellfun(@length, queue);
        served_packets = floor(grant_window / T_pkt_us);
        served_packets = min(served_packets, current_queue_packets);
        used_window = served_packets * T_pkt_us;

        for i = 1:N
            if served_packets(i) > 0
                served_arrivals = queue{i}(1:served_packets(i));
                valid_idx = served_arrivals > replay_warmup;
                if any(valid_idx)
                    d_us = (cycle - served_arrivals(valid_idx)) * T_cycle_us + RTT_us;
                    delay_all_us = [delay_all_us, d_us]; %#ok<AGROW>
                    delay_per_onu_us{i} = [delay_per_onu_us{i}, d_us]; %#ok<AGROW>
                    served_total(i) = served_total(i) + sum(valid_idx);
                end
                queue{i}(1:served_packets(i)) = [];
            end
        end

        arrivals = demand_log(cycle,:);
        for i = 1:N
            if arrivals(i) > 0
                queue{i} = [queue{i}, cycle * ones(1, arrivals(i))]; %#ok<AGROW>
            end
        end
        if cycle > replay_warmup
            demand_total = demand_total + arrivals;
        end

        reported_packets_prev = cellfun(@length, queue);

        throughput_packets_log(cycle) = sum(served_packets);
        actual_utilization_log(cycle) = sum(used_window) / T_data_us;
        wasted_window_log(cycle) = max(0, sum(grant_window - used_window));
        queue_log(cycle,:) = cellfun(@length, queue);
        grant_log(cycle,:) = grant_window;
        served_log(cycle,:) = served_packets;
    end

    if isempty(delay_all_us)
        avg_delay_us = NaN; p95_delay_us = NaN; p99_delay_us = NaN; max_delay_us = NaN;
    else
        avg_delay_us = mean(delay_all_us);
        p95_delay_us = prctile(delay_all_us,95);
        p99_delay_us = prctile(delay_all_us,99);
        max_delay_us = max(delay_all_us);
    end

    total_queue = sum(queue_log(valid_cycles,:),2);
    first_part = total_queue(1:floor(numel(total_queue)/3));
    last_part  = total_queue(floor(2*numel(total_queue)/3):end);
    growthRatio = mean(last_part) / max(mean(first_part),1);

    satisfaction = served_total ./ max(demand_total,1);
    satisfaction = min(satisfaction,1);
    if sum(satisfaction.^2) == 0
        fairness = NaN;
    else
        fairness = (sum(satisfaction)^2) / (N * sum(satisfaction.^2));
    end

    result.avg_delay_us = avg_delay_us;
    result.p95_delay_us = p95_delay_us;
    result.p99_delay_us = p99_delay_us;
    result.max_delay_us = max_delay_us;
    result.avg_throughput_packets_per_cycle = mean(throughput_packets_log(valid_cycles));
    result.avg_throughput_Mbps = mean(throughput_packets_log(valid_cycles)) * T_pkt_us / T_cycle_us * 1000;
    result.avg_actual_utilization = mean(actual_utilization_log(valid_cycles));
    result.avg_wasted_window_us = mean(wasted_window_log(valid_cycles));
    result.avg_queue_length_total = mean(total_queue);
    result.queue_growth_ratio = growthRatio;
    result.is_saturated = growthRatio > 2;
    result.jain_satisfaction_fairness = fairness;
    result.queue_log = queue_log(valid_cycles,:);
    result.grant_log = grant_log(valid_cycles,:);
    result.served_log = served_log(valid_cycles,:);
    result.delay_per_onu_us = delay_per_onu_us;
end

function grant = allocate_alpha_excess(request, alpha, Wmax, capacity, N)
    initial = min(request, Wmax);
    unused = sum(Wmax - initial);
    need = max(request - Wmax, 0);
    overloaded = need > 1e-12;

    extra = zeros(1,N);
    if unused > 1e-12 && any(overloaded)
        need_share = zeros(1,N);
        need_share(overloaded) = need(overloaded) / sum(need(overloaded));

        equal_share = zeros(1,N);
        equal_share(overloaded) = 1 / sum(overloaded);

        weight = (1-alpha)*need_share + alpha*equal_share;
        weight = weight / sum(weight);

        remaining_unused = unused;
        remaining_need = need;

        for roundIdx = 1:N
            active = remaining_need > 1e-12 & weight > 0;
            if ~any(active) || remaining_unused <= 1e-12
                break;
            end

            w = zeros(1,N);
            w(active) = weight(active) / sum(weight(active));
            share = remaining_unused * w;
            capped = min(share, remaining_need);

            extra = extra + capped;
            remaining_unused = remaining_unused - sum(capped);
            remaining_need = remaining_need - capped;
        end
    end

    grant = initial + extra;
    if sum(grant) > capacity
        grant = grant * capacity / sum(grant);
    end
end

function S = aggregate_alpha_results(T)
    groups = unique(T(:,{'traffic_case','rho','alpha'}),'rows');
    rows = {};
    outRow = 0;
    metrics = {'avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms','throughput_Mbps','actualUtil','wasted_us','avgQueue','growthRatio','fairness'};

    for g = 1:height(groups)
        mask = strcmp(T.traffic_case, groups.traffic_case(g)) & abs(T.rho - groups.rho(g)) < 1e-12 & abs(T.alpha - groups.alpha(g)) < 1e-12;
        Tg = T(mask,:);
        outRow = outRow + 1;
        row = {groups.traffic_case(g), groups.rho(g), groups.alpha(g), height(Tg)};
        for m = 1:numel(metrics)
            x = Tg.(metrics{m});
            mu = mean(x,'omitnan');
            sd = std(x,'omitnan');
            n = sum(~isnan(x));
            if n > 1
                ci = tinv_fallback(0.975,n-1) * sd / sqrt(n);
            else
                ci = NaN;
            end
            row = [row, {mu, sd, ci}]; %#ok<AGROW>
        end
        rows(outRow,:) = row; %#ok<AGROW>
    end

    names = {'traffic_case','rho','alpha','nSeeds'};
    for m = 1:numel(metrics)
        names{end+1} = [metrics{m} '_mean']; %#ok<AGROW>
        names{end+1} = [metrics{m} '_std']; %#ok<AGROW>
        names{end+1} = [metrics{m} '_ci95']; %#ok<AGROW>
    end
    S = cell2table(rows,'VariableNames',names);
end

function tcrit = tinv_fallback(p,df)
    if exist('tinv','file') == 2
        tcrit = tinv(p,df);
    else
        % Conservative normal-ish fallback for n=5. This avoids toolbox failure.
        if df == 4
            tcrit = 2.776;
        elseif df == 9
            tcrit = 2.262;
        else
            tcrit = 1.96;
        end
    end
end

function plot_alpha_metric(S, trafficCase, metricName, yLabelText, outFile)
    mask = strcmp(S.traffic_case, trafficCase);
    T = S(mask,:);
    rhos = unique(T.rho);

    f = figure('Visible','off'); hold on; grid on; box on;
    for i = 1:numel(rhos)
        sub = T(abs(T.rho-rhos(i))<1e-12,:);
        [~,ord] = sort(sub.alpha); sub = sub(ord,:);
        plot(sub.alpha, sub.(metricName), '-o', 'LineWidth', 1.4, 'DisplayName', sprintf('rho = %.1f', rhos(i)));
    end
    xlabel('\alpha'); ylabel(yLabelText);
    title([strrep(yLabelText,'_',' ') ' vs \alpha (' trafficCase ')']);
    legend('Location','bestoutside');
    saveas(f,outFile); close(f);
end

function make_alpha_heatmap(S, trafficCase, metricName, titleText, outFile)
    mask = strcmp(S.traffic_case, trafficCase);
    T = S(mask,:);
    rhos = unique(T.rho);
    alphas = unique(T.alpha);
    M = nan(numel(rhos), numel(alphas));
    for i = 1:numel(rhos)
        for j = 1:numel(alphas)
            idx = abs(T.rho-rhos(i))<1e-12 & abs(T.alpha-alphas(j))<1e-12;
            if any(idx)
                M(i,j) = T.(metricName)(find(idx,1));
            end
        end
    end
    f = figure('Visible','off');
    imagesc(alphas, rhos, M);
    set(gca,'YDir','normal');
    colorbar;
    xlabel('\alpha'); ylabel('Offered load \rho');
    title([titleText ' (' trafficCase ')']);
    saveas(f,outFile); close(f);
end
