function result = extra_run_epon_simulator_custom(P, algorithm_name, rho, load_weight, seed, traffic_model, opts)
%EXTRA_RUN_EPON_SIMULATOR_CUSTOM Fixed-cycle EPON simulator for robustness tests.
%
% Supports custom load weights and Poisson or ON/OFF bursty traffic.
% This is intentionally aligned with run_epon_simulator.m but avoids
% changing the main thesis code.

    if nargin < 6 || isempty(traffic_model)
        traffic_model = 'poisson';
    end
    if nargin < 7
        opts = struct();
    end
    if ~isfield(opts, 'num_cycles'), opts.num_cycles = P.num_cycles; end
    if ~isfield(opts, 'warmup_cycles'), opts.warmup_cycles = P.warmup_cycles; end
    if ~isfield(opts, 'on_probability'), opts.on_probability = 0.30; end
    if ~isfield(opts, 'p_on_to_off'), opts.p_on_to_off = 0.10; end
    if ~isfield(opts, 'p_off_to_on')
        opts.p_off_to_on = opts.on_probability * opts.p_on_to_off / max(1-opts.on_probability, eps);
    end

    rng(seed);

    N = P.N;
    T_pkt = P.T_pkt_us;
    num_cycles = opts.num_cycles;
    warmup = opts.warmup_cycles;

    load_weight = load_weight(:)';
    load_weight = load_weight / sum(load_weight);

    packets_per_cycle_capacity = P.T_data_us / P.T_pkt_us;
    total_mean_arrivals = rho * packets_per_cycle_capacity;
    lambda = total_mean_arrivals * load_weight;

    queue = cell(1,N);
    for i = 1:N
        queue{i} = [];
    end
    reported_packets_prev = zeros(1,N);

    % ON/OFF bursty state initialization
    on_state = rand(1,N) < opts.on_probability;

    delay_all_us = [];
    delay_per_onu_us = cell(1,N);
    for i = 1:N, delay_per_onu_us{i} = []; end
    served_total = zeros(1,N);
    demand_total = zeros(1,N);

    throughput_packets_log = zeros(num_cycles,1);
    scheduled_utilization_log = zeros(num_cycles,1);
    actual_utilization_log = zeros(num_cycles,1);
    wasted_window_log = zeros(num_cycles,1);
    queue_log = zeros(num_cycles,N);
    grant_log = zeros(num_cycles,N);
    used_window_log = zeros(num_cycles,N);
    served_log = zeros(num_cycles,N);
    demand_log = zeros(num_cycles,N);

    for cycle = 1:num_cycles
        request_window_prev = reported_packets_prev * T_pkt;
        grant_window = extra_allocate_grant(algorithm_name, request_window_prev, P);

        if sum(grant_window) > P.T_data_us
            grant_window = grant_window * P.T_data_us / sum(grant_window);
        end
        if sum(grant_window) + N * P.T_guard_us > P.T_cycle_us + 1e-9
            error('Cycle capacity violated at cycle %d.', cycle);
        end

        current_queue_packets = cellfun(@length, queue);
        served_packets = floor(grant_window / T_pkt);
        served_packets = min(served_packets, current_queue_packets);
        used_window = served_packets * T_pkt;

        for i = 1:N
            if served_packets(i) > 0
                served_arrival_cycles = queue{i}(1:served_packets(i));
                valid_idx = served_arrival_cycles > warmup;
                if any(valid_idx)
                    valid_arrivals = served_arrival_cycles(valid_idx);
                    packet_delay_us = (cycle - valid_arrivals) * P.T_cycle_us + P.RTT_us;
                    delay_all_us = [delay_all_us, packet_delay_us]; %#ok<AGROW>
                    delay_per_onu_us{i} = [delay_per_onu_us{i}, packet_delay_us]; %#ok<AGROW>
                    served_total(i) = served_total(i) + sum(valid_idx);
                end
                queue{i}(1:served_packets(i)) = [];
            end
        end

        arrivals = extra_generate_arrivals(lambda, traffic_model, on_state, opts);

        % Evolve ON/OFF state after using current state for arrivals.
        if strcmpi(traffic_model, 'onoff') || strcmpi(traffic_model, 'bursty')
            for i = 1:N
                if on_state(i)
                    if rand < opts.p_on_to_off, on_state(i) = false; end
                else
                    if rand < opts.p_off_to_on, on_state(i) = true; end
                end
            end
        end

        for i = 1:N
            if arrivals(i) > 0
                queue{i} = [queue{i}, cycle * ones(1, arrivals(i))]; %#ok<AGROW>
            end
        end
        if cycle > warmup
            demand_total = demand_total + arrivals;
        end

        reported_packets_prev = cellfun(@length, queue);

        throughput_packets_log(cycle) = sum(served_packets);
        scheduled_utilization_log(cycle) = sum(grant_window) / P.T_data_us;
        actual_utilization_log(cycle) = sum(used_window) / P.T_data_us;
        wasted_window_log(cycle) = max(sum(grant_window - used_window), 0);
        queue_log(cycle,:) = cellfun(@length, queue);
        grant_log(cycle,:) = grant_window;
        used_window_log(cycle,:) = used_window;
        served_log(cycle,:) = served_packets;
        demand_log(cycle,:) = arrivals;
    end

    valid_cycles = (warmup+1):num_cycles;

    result.algorithm_name = algorithm_name;
    result.rho = rho;
    result.seed = seed;
    result.traffic_model = traffic_model;
    result.load_weight = load_weight;
    result.lambda = lambda;

    result.delay_all_us = delay_all_us;
    result.delay_per_onu_us = delay_per_onu_us;
    result.throughput_packets_log = throughput_packets_log(valid_cycles);
    result.scheduled_utilization_log = scheduled_utilization_log(valid_cycles);
    result.actual_utilization_log = actual_utilization_log(valid_cycles);
    result.wasted_window_log = wasted_window_log(valid_cycles);
    result.queue_log = queue_log(valid_cycles,:);
    result.grant_log = grant_log(valid_cycles,:);
    result.used_window_log = used_window_log(valid_cycles,:);
    result.served_log = served_log(valid_cycles,:);
    result.demand_log = demand_log(valid_cycles,:);
    result.served_total = served_total;
    result.demand_total = demand_total;

    if isempty(delay_all_us)
        result.avg_delay_us = NaN; result.p95_delay_us = NaN; result.p99_delay_us = NaN; result.max_delay_us = NaN;
    else
        result.avg_delay_us = mean(delay_all_us);
        result.p95_delay_us = extra_percentile_value(delay_all_us,95);
        result.p99_delay_us = extra_percentile_value(delay_all_us,99);
        result.max_delay_us = max(delay_all_us);
    end

    result.avg_throughput_packets_per_cycle = mean(result.throughput_packets_log);
    result.avg_throughput_Mbps = result.avg_throughput_packets_per_cycle * P.packet_bits / (P.T_cycle_us*1e-6) / 1e6;
    result.avg_scheduled_utilization = mean(result.scheduled_utilization_log);
    result.avg_actual_utilization = mean(result.actual_utilization_log);
    result.avg_wasted_window_us = mean(result.wasted_window_log);
    result.avg_queue_length_total = mean(sum(result.queue_log,2));
    result.wasted_pct_data = 100 * result.avg_wasted_window_us / P.T_data_us;
    result.wasted_pct_cycle = 100 * result.avg_wasted_window_us / P.T_cycle_us;

    satisfaction = served_total ./ max(demand_total, 1);
    satisfaction = min(max(satisfaction, 0), 1);
    result.satisfaction = satisfaction;
    if sum(satisfaction.^2) == 0
        result.jain_satisfaction_fairness = NaN;
    else
        result.jain_satisfaction_fairness = (sum(satisfaction)^2)/(N*sum(satisfaction.^2));
    end

    result.avg_delay_per_onu_us = NaN(1,N);
    for i = 1:N
        if ~isempty(delay_per_onu_us{i})
            result.avg_delay_per_onu_us(i) = mean(delay_per_onu_us{i});
        end
    end

    total_queue = sum(result.queue_log,2);
    nLog = length(total_queue);
    first_part = total_queue(1:max(1,floor(nLog/3)));
    last_part = total_queue(max(1,floor(2*nLog/3)):end);
    result.queue_growth_ratio = mean(last_part) / max(mean(first_part), 1);
    result.is_saturated = result.queue_growth_ratio > 2;
end

function arrivals = extra_generate_arrivals(lambda, traffic_model, on_state, opts)
    switch lower(traffic_model)
        case 'poisson'
            arrivals = extra_poisson_random(lambda);
        case {'onoff','bursty'}
            pOn = opts.on_probability;
            lambda_on = lambda / max(pOn, eps);
            effective_lambda = zeros(size(lambda));
            effective_lambda(on_state) = lambda_on(on_state);
            arrivals = extra_poisson_random(effective_lambda);
        otherwise
            error('Unknown traffic_model: %s', traffic_model);
    end
end

function grant = extra_allocate_grant(algorithm_name, request, P)
    N = P.N; Wmax = P.W_max_us; capacity = P.T_data_us;
    switch lower(algorithm_name)
        case 'fixed'
            grant = Wmax * ones(1,N);
        case 'limited'
            grant = min(request, Wmax);
        case 'demand_proportional'
            if sum(request) <= capacity
                grant = request;
            elseif sum(request) > 0
                grant = request * capacity / sum(request);
            else
                grant = zeros(1,N);
            end
        case 'excess'
            initial = min(request, Wmax);
            unused = sum(Wmax - initial);
            need = max(request - Wmax, 0);
            extra = zeros(1,N);
            remaining_unused = unused;
            remaining_need = need;
            for round_idx = 1:N
                active = remaining_need > 1e-12;
                if ~any(active) || remaining_unused <= 1e-12, break; end
                share = zeros(1,N);
                share(active) = remaining_unused * remaining_need(active) / sum(remaining_need(active));
                capped_share = min(share, remaining_need);
                extra = extra + capped_share;
                remaining_unused = remaining_unused - sum(capped_share);
                remaining_need = remaining_need - capped_share;
            end
            grant = initial + extra;
        otherwise
            error('Unknown algorithm_name: %s', algorithm_name);
    end
    if sum(grant) > capacity
        grant = grant * capacity / sum(grant);
    end
end

function arrivals = extra_poisson_random(lambda)
    if exist('poissrnd','file') == 2
        arrivals = poissrnd(lambda);
        return;
    end
    arrivals = zeros(size(lambda));
    for idx = 1:numel(lambda)
        L = exp(-lambda(idx));
        k = 0; p = 1;
        while p > L
            k = k + 1;
            p = p * rand;
        end
        arrivals(idx) = k - 1;
    end
end

function p = extra_percentile_value(x,q)
    x = sort(x(:)); n = numel(x);
    if n == 0, p = NaN; return; end
    if q <= 0, p = x(1); return; end
    if q >= 100, p = x(end); return; end
    pos = 1 + (n-1)*q/100;
    lo = floor(pos); hi = ceil(pos);
    if lo == hi
        p = x(lo);
    else
        p = x(lo) + (pos-lo)*(x(hi)-x(lo));
    end
end
