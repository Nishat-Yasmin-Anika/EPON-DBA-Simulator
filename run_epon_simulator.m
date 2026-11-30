function result = run_epon_simulator(P, algorithm_name, rho, traffic_case, seed)
%RUN_EPON_SIMULATOR Fixed-cycle MPCP-inspired EPON upstream DBA simulator.
%
% Modeling choices:
% 1. This is NOT full IPACT interleaved polling.
% 2. OLT grants in cycle k are based on reports from cycle k-1.
% 3. New arrivals in cycle k cannot be transmitted until a later cycle.
% 4. Packet delay includes one fixed cycle report/grant offset plus RTT.
% 5. Offered load rho maps to average packets/cycle as:
%       total_mean_arrivals = rho * (T_data_us / T_pkt_us)
%
% Algorithms:
%   fixed               Fixed Equal Window Allocation
%   limited             Fixed-Cycle Limited Service DBA
%   demand_proportional Fixed-Cycle Demand-Proportional service
%   excess              Excess Bandwidth Redistribution DBA

    rng(seed);

    N = P.N;
    T_cycle = P.T_cycle_us;
    T_pkt = P.T_pkt_us;
    warmup = P.warmup_cycles;
    num_cycles = P.num_cycles;

    % -----------------------------
    % Load distribution and lambda
    % -----------------------------
    load_weight = get_load_weight(N, traffic_case);
    load_weight = load_weight / sum(load_weight);

    packets_per_cycle_capacity = P.T_data_us / P.T_pkt_us;
    total_mean_arrivals = rho * packets_per_cycle_capacity;
    lambda = total_mean_arrivals * load_weight;

    % -----------------------------
    % Queue initialization
    % Each queue stores arrival cycle numbers of packets.
    % -----------------------------
    queue = cell(1, N);
    for i = 1:N
        queue{i} = [];
    end

    % Report from previous cycle. Grants use this stale report.
    reported_packets_prev = zeros(1, N);

    % -----------------------------
    % Logs and counters
    % -----------------------------
    delay_all_us = [];
    delay_per_onu_us = cell(1, N);
    for i = 1:N
        delay_per_onu_us{i} = [];
    end

    served_total = zeros(1, N);       % post-warmup served packets, by ONU
    demand_total = zeros(1, N);       % post-warmup arrivals, by ONU

    throughput_packets_log = zeros(num_cycles, 1);
    scheduled_utilization_log = zeros(num_cycles, 1);
    actual_utilization_log = zeros(num_cycles, 1);
    wasted_window_log = zeros(num_cycles, 1);
    queue_log = zeros(num_cycles, N);
    grant_log = zeros(num_cycles, N);
    used_window_log = zeros(num_cycles, N);
    served_log = zeros(num_cycles, N);
    demand_log = zeros(num_cycles, N);

    % -----------------------------
    % Main fixed-cycle loop
    % -----------------------------
    for cycle = 1:num_cycles

        % A. OLT allocates grants using last cycle's report.
        request_window_prev = reported_packets_prev * T_pkt;
        grant_window = allocate_grant(algorithm_name, request_window_prev, P);

        % Safety: enforce fixed-cycle capacity.
        if sum(grant_window) > P.T_data_us
            grant_window = grant_window * P.T_data_us / sum(grant_window);
        end

        if sum(grant_window) + N * P.T_guard_us > P.T_cycle_us + 1e-9
            error('Cycle capacity violated at cycle %d.', cycle);
        end

        % B. ONUs transmit packets already waiting in queue.
        current_queue_packets = cellfun(@length, queue);
        served_packets = floor(grant_window / T_pkt);
        served_packets = min(served_packets, current_queue_packets);
        used_window = served_packets * T_pkt;

        for i = 1:N
            if served_packets(i) > 0
                served_arrival_cycles = queue{i}(1:served_packets(i));

                % Only post-warmup arrivals contribute to delay statistics.
                valid_idx = served_arrival_cycles > warmup;
                if any(valid_idx)
                    valid_arrivals = served_arrival_cycles(valid_idx);

                    % Cycle-quantized delay + fixed RTT.
                    packet_delay_us = (cycle - valid_arrivals) * T_cycle + P.RTT_us;

                    delay_all_us = [delay_all_us, packet_delay_us]; %#ok<AGROW>
                    delay_per_onu_us{i} = [delay_per_onu_us{i}, packet_delay_us]; %#ok<AGROW>
                    served_total(i) = served_total(i) + sum(valid_idx);
                end

                % Remove served packets from queue.
                queue{i}(1:served_packets(i)) = [];
            end
        end

        % C. New arrivals occur during this cycle and will be reported after.
        arrivals = poisson_random(lambda);
        for i = 1:N
            if arrivals(i) > 0
                queue{i} = [queue{i}, cycle * ones(1, arrivals(i))]; %#ok<AGROW>
            end
        end

        if cycle > warmup
            demand_total = demand_total + arrivals;
        end

        % D. ONUs report current queue for the next cycle.
        reported_packets_prev = cellfun(@length, queue);

        % E. Logs.
        throughput_packets_log(cycle) = sum(served_packets);
        scheduled_utilization_log(cycle) = sum(grant_window) / P.T_data_us;
        actual_utilization_log(cycle) = sum(used_window) / P.T_data_us;
        wasted_window_log(cycle) = max(sum(grant_window - used_window), 0);
        queue_log(cycle, :) = cellfun(@length, queue);
        grant_log(cycle, :) = grant_window;
        used_window_log(cycle, :) = used_window;
        served_log(cycle, :) = served_packets;
        demand_log(cycle, :) = arrivals;
    end

    % -----------------------------
    % Remove warmup cycles from logs
    % -----------------------------
    valid_cycles = (warmup + 1):num_cycles;

    result.algorithm_name = algorithm_name;
    result.rho = rho;
    result.traffic_case = traffic_case;
    result.seed = seed;
    result.load_weight = load_weight;
    result.lambda = lambda;

    result.delay_all_us = delay_all_us;
    result.delay_per_onu_us = delay_per_onu_us;

    result.throughput_packets_log = throughput_packets_log(valid_cycles);
    result.scheduled_utilization_log = scheduled_utilization_log(valid_cycles);
    result.actual_utilization_log = actual_utilization_log(valid_cycles);
    result.wasted_window_log = wasted_window_log(valid_cycles);
    result.queue_log = queue_log(valid_cycles, :);
    result.grant_log = grant_log(valid_cycles, :);
    result.used_window_log = used_window_log(valid_cycles, :);
    result.served_log = served_log(valid_cycles, :);
    result.demand_log = demand_log(valid_cycles, :);

    result.served_total = served_total;
    result.demand_total = demand_total;

    % -----------------------------
    % Summary metrics
    % -----------------------------
    if isempty(delay_all_us)
        result.avg_delay_us = NaN;
        result.p95_delay_us = NaN;
    else
        result.avg_delay_us = mean(delay_all_us);
        result.p95_delay_us = percentile_value(delay_all_us, 95);
    end

    result.avg_throughput_packets_per_cycle = mean(result.throughput_packets_log);
    result.avg_throughput_Mbps = result.avg_throughput_packets_per_cycle * ...
        P.packet_bits / (P.T_cycle_us * 1e-6) / 1e6;

    result.avg_scheduled_utilization = mean(result.scheduled_utilization_log);
    result.avg_actual_utilization = mean(result.actual_utilization_log);
    result.avg_wasted_window_us = mean(result.wasted_window_log);
    result.avg_queue_length_total = mean(sum(result.queue_log, 2));

    % Demand-normalized fairness: satisfaction_i = served_i / demand_i.
    satisfaction = served_total ./ max(demand_total, 1);
    satisfaction = min(max(satisfaction, 0), 1);
    result.satisfaction = satisfaction;

    if sum(satisfaction.^2) == 0
        result.jain_satisfaction_fairness = NaN;
    else
        result.jain_satisfaction_fairness = ...
            (sum(satisfaction)^2) / (N * sum(satisfaction.^2));
    end

    % Per-ONU average delay.
    result.avg_delay_per_onu_us = NaN(1, N);
    for i = 1:N
        if ~isempty(delay_per_onu_us{i})
            result.avg_delay_per_onu_us(i) = mean(delay_per_onu_us{i});
        end
    end

    % Queue stability / saturation flag.
    total_queue = sum(result.queue_log, 2);
    nLog = length(total_queue);
    first_part = total_queue(1:max(1, floor(nLog/3)));
    last_part = total_queue(max(1, floor(2*nLog/3)):end);
    result.queue_growth_ratio = mean(last_part) / max(mean(first_part), 1);
    result.is_saturated = result.queue_growth_ratio > 2;
end

% =====================================================================
% Load distribution
% =====================================================================
function load_weight = get_load_weight(N, traffic_case)
    switch lower(traffic_case)
        case 'symmetric'
            load_weight = ones(1, N);

        case 'asymmetric'
            if N == 16
                % ONU 1-4 heavy, ONU 5-10 medium, ONU 11-16 light.
                load_weight = [ ...
                    0.10 0.10 0.10 0.10, ...
                    0.05 0.05 0.05 0.05 0.05 0.05, ...
                    0.0167 0.0167 0.0167 0.0167 0.0167 0.0167 ...
                ];
            else
                % Generic fallback for quick tests.
                load_weight = linspace(2.0, 0.5, N);
            end

        otherwise
            error('Unknown traffic case: %s', traffic_case);
    end
end

% =====================================================================
% DBA grant allocation
% =====================================================================
function grant = allocate_grant(algorithm_name, request, P)
    N = P.N;
    Wmax = P.W_max_us;
    capacity = P.T_data_us;

    switch lower(algorithm_name)
        case 'fixed'
            % Fixed Equal Window Allocation.
            % Unconditional scheduled window every cycle. Empty scheduled
            % slots become wasted capacity, measured separately.
            grant = Wmax * ones(1, N);

        case 'limited'
            % Fixed-Cycle Limited Service DBA.
            grant = min(request, Wmax);

        case 'demand_proportional'
            % Fixed-Cycle Demand-Proportional / Gated-inspired Service.
            % Not true IPACT-gated because the cycle length is fixed.
            if sum(request) <= capacity
                grant = request;
            elseif sum(request) > 0
                grant = request * capacity / sum(request);
            else
                grant = zeros(1, N);
            end

        case 'excess'
            % Excess Bandwidth Redistribution DBA.
            initial = min(request, Wmax);
            unused = sum(Wmax - initial);
            need = max(request - Wmax, 0);

            extra = zeros(1, N);
            remaining_unused = unused;
            remaining_need = need;

            % Multi-round capped redistribution. Prevents granting more
            % bandwidth than an ONU has requested.
            for round_idx = 1:N
                active = remaining_need > 1e-12;
                if ~any(active) || remaining_unused <= 1e-12
                    break;
                end

                share = zeros(1, N);
                share(active) = remaining_unused * remaining_need(active) / sum(remaining_need(active));
                capped_share = min(share, remaining_need);

                extra = extra + capped_share;
                remaining_unused = remaining_unused - sum(capped_share);
                remaining_need = remaining_need - capped_share;
            end

            grant = initial + extra;

        otherwise
            error('Unknown algorithm name: %s', algorithm_name);
    end

    if sum(grant) > capacity
        grant = grant * capacity / sum(grant);
    end
end

% =====================================================================
% Poisson arrivals with toolbox fallback
% =====================================================================
function arrivals = poisson_random(lambda)
    % Uses Statistics Toolbox poissrnd when available; otherwise uses
    % Knuth's algorithm. Lambda values here are moderate, so fallback is OK.
    if exist('poissrnd', 'file') == 2
        arrivals = poissrnd(lambda);
        return;
    end

    arrivals = zeros(size(lambda));
    for idx = 1:numel(lambda)
        L = exp(-lambda(idx));
        k = 0;
        p = 1;
        while p > L
            k = k + 1;
            p = p * rand;
        end
        arrivals(idx) = k - 1;
    end
end

% =====================================================================
% Percentile helper without Statistics Toolbox dependency
% =====================================================================
function p = percentile_value(x, q)
    x = sort(x(:));
    n = numel(x);
    if n == 0
        p = NaN;
        return;
    end
    if q <= 0
        p = x(1);
        return;
    elseif q >= 100
        p = x(end);
        return;
    end
    pos = 1 + (n - 1) * q / 100;
    lo = floor(pos);
    hi = ceil(pos);
    if lo == hi
        p = x(lo);
    else
        p = x(lo) + (pos - lo) * (x(hi) - x(lo));
    end
end
