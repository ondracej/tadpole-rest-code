function R = sleapRebound(As, varargin)
%SLEAPREBOUND  A natural test of homeostatic regulation: when neighbours
%break an animal's rest, does it make up for it (return to rest sooner,
%rest longer next time, or rest more in the following minutes)?
%
%   R = sleapRebound({A1, A2x}, 'Names', {'11-09', '19-17'}, ...
%                    'OutFile', [d61 'sleap_rebound.xlsx'])
%
%   A. AFTER EACH BOUT END. Rest bouts (>= 'MinBoutS') that end within
%      'WinS' s after an approach by a moving neighbour (< 'ApproachMm',
%      farther for 'PreS' s before) are "woken"; bouts that end with no
%      animal within 2 x ApproachMm from PreS before to the end are
%      "spontaneous". For both: time until the next rest bout starts and
%      the length of that next bout. Compared within phase and length of
%      the interrupted bout ('LenBinsS'), and per animal (sign test of
%      woken - spontaneous, means over strata). Homeostasis predicts: after
%      being woken, the next bout comes sooner and/or lasts longer.
%      Caveat: a woken animal may simply be near others afterwards; the
%      distance to the nearest neighbour at the start of the next bout is
%      printed for both kinds.
%   B. OVER MINUTES. 'BinMin'-min bins per animal: does the number of
%      neighbour-caused wakes in the previous 'LagBins' bins predict rest in
%      the next bin, beyond the animal's own rest in those bins? OLS with
%      animal x phase intercepts; p from shuffling the wake counts across
%      bins within each animal and phase ('NShuffle').
    p = inputParser;
    p.addParameter('Names', {});
    p.addParameter('ApproachMm', 5);
    p.addParameter('PreS', 2);
    p.addParameter('WinS', 5);
    p.addParameter('MinBoutS', 3);
    p.addParameter('LenBinsS', [3 10 30 Inf]);
    p.addParameter('BinMin', 10);
    p.addParameter('LagBins', 3);
    p.addParameter('NShuffle', 1000);
    p.addParameter('OutFile', '');
    p.parse(varargin{:}); opt = p.Results;
    if ~iscell(As), As = {As}; end
    rng(1);
    phN = {'dark', 'light'};
    EV = cell(0, 9);              % animal, phase, kind, boutLenS, latencyS, nextLenS, nnNextMm, session, t
    BN = cell(0, 6);              % animal, phase, session, bin index, rest fraction, woken count
    for s = 1:numel(As)
        A = As{s}; pxmm = A.pxPerMm; thr = A.restSpeedPx; Rpx = opt.ApproachMm * pxmm;
        sn = sprintf('S%d', s); if ~isempty(opt.Names), sn = opt.Names{s}; end
        for b = 1:numel(A.blocks)
            t = A.blocks(b).t(:); X = A.blocks(b).X; Y = A.blocks(b).Y; lab = A.blocks(b).labels;
            if numel(t) < 100, continue; end
            n = numel(t); nA = size(X, 2); dtm = median(diff(t));
            ph = interp1(A.phaseT, double(A.phaseV), t, 'nearest', 'extrap');
            spd = speed2s(t, X, Y); valid = isfinite(spd); rest = spd < thr & valid;
            gap = [true; diff(t) > 3 * dtm];
            nPre = max(1, round(opt.PreS / dtm)); nWin = max(1, round(opt.WinS / dtm));
            binS = opt.BinMin * 60; bIdx = floor((t - t(1)) / binS) + 1;
            for i = 1:nA
                [bs, be] = bouts(rest(:, i), gap, t, opt.MinBoutS);
                D = inf(n, nA);
                for j = 1:nA
                    if j ~= i, D(:, j) = hypot(X(:, i) - X(:, j), Y(:, i) - Y(:, j)); end
                end
                D(isnan(D)) = Inf; nearest = min(D, [], 2);
                % approach onsets by moving neighbours
                apr = false(n, 1);
                for j = 1:nA
                    if j == i, continue; end
                    k = find(D(:, j) <= Rpx & spd(:, j) >= thr);
                    for kk = k(:)'
                        if kk > nPre && all(D(kk - nPre:kk - 1, j) > Rpx), apr(kk) = true; end
                    end
                end
                ca = cumsum([0; apr]); cf = cumsum([0; nearest <= 2 * Rpx]);
                wokeEnd = false(numel(be), 1);
                for q = 1:numel(be)
                    e = be(q); s0 = bs(q);
                    if e + 1 > n || ~valid(e + 1, i) || gap(e + 1), continue; end
                    lo = max(s0, e - nWin + 1);
                    woken = (ca(e + 1) - ca(lo)) > 0;                     % approach in the last WinS s of the bout
                    lo2 = max(1, e - nPre - nWin);
                    alone = (cf(e + 1) - cf(lo2)) == 0;
                    if ~woken && ~alone, continue; end
                    wokeEnd(q) = woken;
                    % next bout in the same segment
                    nq = q + 1;
                    if nq > numel(bs) || any(gap(e + 1:bs(nq))), continue; end
                    lat = t(bs(nq)) - t(e); nl = t(be(nq)) - t(bs(nq)) + dtm;
                    EV(end + 1, :) = {lab{i}, phN{ph(e) + 1}, ternary(woken, 'woken', 'spontaneous'), ...
                        t(e) - t(s0) + dtm, lat, nl, nearest(bs(nq)) / pxmm, sn, t(e)}; %#ok<AGROW>
                end
                % bins: rest fraction and neighbour-caused wakes
                for g = 1:max(bIdx)
                    m = bIdx == g & valid(:, i);
                    if sum(m) * dtm < 0.5 * binS, continue; end
                    nw = sum(wokeEnd & ismember(be(:), find(bIdx == g)));
                    BN(end + 1, :) = {lab{i}, phN{round(mean(ph(m))) + 1}, sn, g + 1000 * b, mean(rest(m, i)), nw}; %#ok<AGROW>
                end
            end
        end
    end
    TE = cell2table(EV, 'VariableNames', {'animal', 'phase', 'kind', 'boutS', 'latencyS', 'nextBoutS', ...
                    'nearestAtNextMm', 'session', 'tS'});
    TB = cell2table(BN, 'VariableNames', {'animal', 'phase', 'session', 'bin', 'rest', 'woken'});
    % ---- A: event comparison ------------------------------------------------------------------
    edges = opt.LenBinsS;
    TE.lenBin = discretize(TE.boutS, edges);
    rows = {};
    for q = 1:2
        for a = 1:numel(edges) - 1
            m = strcmp(TE.phase, phN{q}) & TE.lenBin == a;
            w = m & strcmp(TE.kind, 'woken'); sp = m & strcmp(TE.kind, 'spontaneous');
            if sum(w) < 5 || sum(sp) < 5, continue; end
            rows(end + 1, :) = {phN{q}, sprintf('%g-%g', edges(a), edges(a + 1)), sum(w), sum(sp), ...
                median(TE.latencyS(w)), median(TE.latencyS(sp)), median(TE.nextBoutS(w)), median(TE.nextBoutS(sp)), ...
                median(TE.nearestAtNextMm(w)), median(TE.nearestAtNextMm(sp))}; %#ok<AGROW>
        end
    end
    TS = cell2table(rows, 'VariableNames', {'phase', 'interruptedBoutS', 'nWoken', 'nSpont', ...
        'latencyWoken', 'latencySpont', 'nextBoutWoken', 'nextBoutSpont', 'nearestMmWoken', 'nearestMmSpont'});
    % per animal: woken - spontaneous, stratified (mean of within-stratum differences of means)
    an = unique(TE.animal); rowsA = {};
    for k = 1:numel(an)
        for q = 1:2
            dl = []; dn = []; nw = 0;
            for a = 1:numel(edges) - 1
                m = strcmp(TE.animal, an{k}) & strcmp(TE.phase, phN{q}) & TE.lenBin == a;
                w = m & strcmp(TE.kind, 'woken'); sp = m & strcmp(TE.kind, 'spontaneous');
                if sum(w) < 3 || sum(sp) < 3, continue; end
                dl(end + 1) = mean(log(TE.latencyS(w))) - mean(log(TE.latencyS(sp))); %#ok<AGROW>
                dn(end + 1) = mean(log(TE.nextBoutS(w))) - mean(log(TE.nextBoutS(sp))); %#ok<AGROW>
                nw = nw + sum(w);
            end
            if isempty(dl), continue; end
            rowsA(end + 1, :) = {an{k}, phN{q}, nw, exp(mean(dl)), exp(mean(dn))}; %#ok<AGROW>
        end
    end
    TA = cell2table(rowsA, 'VariableNames', {'animal', 'phase', 'nWoken', 'latencyRatioWokenOverSpont', ...
                    'nextBoutRatioWokenOverSpont'});
    fprintf('\n=== A. AFTER A BOUT ENDS: woken by a neighbour vs spontaneous (medians, s) ===\n'); disp(TS)
    fprintf('Per animal (geometric-mean ratio woken / spontaneous, matched by phase and interrupted-bout length):\n'); disp(TA)
    for q = 1:2
        m = strcmp(TA.phase, phN{q}); if sum(m) < 3, continue; end
        fprintf(['  %s: return to rest after being woken %.2f x as long as after a spontaneous end (shorter in %d of %d animals, p = %.3g); ', ...
                 'next bout %.2f x as long (longer in %d of %d, p = %.3g)\n'], phN{q}, ...
                exp(mean(log(TA.latencyRatioWokenOverSpont(m)))), sum(TA.latencyRatioWokenOverSpont(m) < 1), sum(m), ...
                signTest(log(TA.latencyRatioWokenOverSpont(m))), exp(mean(log(TA.nextBoutRatioWokenOverSpont(m)))), ...
                sum(TA.nextBoutRatioWokenOverSpont(m) > 1), sum(m), signTest(log(TA.nextBoutRatioWokenOverSpont(m))));
    end
    fprintf('  Homeostasis predicts ratios < 1 for the return to rest and > 1 for the next bout.\n');
    % ---- B: minutes --------------------------------------------------------------------------
    [y, Xp, W, grp] = lagDesign(TB, opt.LagBins);
    RB = table();
    if numel(y) > 20
        beta = fitOLS(y, Xp, W, grp);
        nul = zeros(opt.NShuffle, 1); ug = unique(grp);
        for r = 1:opt.NShuffle
            Ws = W;
            for g = ug(:)'
                m = grp == g; v = Ws(m); Ws(m) = v(randperm(numel(v)));
            end
            bn = fitOLS(y, Xp, Ws, grp); nul(r) = bn;
        end
        pB = mean(abs(nul) >= abs(beta));
        fprintf(['\n=== B. OVER MINUTES (%g-min bins): rest in the next bin vs neighbour-caused wakes in the previous %d bins ===\n', ...
                 '  %d bins; +%.3f rest fraction per wake (controlling for own rest in those bins); p = %.3g (shuffled wakes)\n', ...
                 '  Homeostasis predicts a positive effect (more disturbance -> more rest afterwards).\n'], ...
                opt.BinMin, opt.LagBins, numel(y), beta, pB);
        RB = table(numel(y), beta, pB, 'VariableNames', {'bins', 'restPerWake', 'pShuffle'});
    end
    R.events = TE; R.strata = TS; R.perAnimal = TA; R.bins = TB; R.minutes = RB; R.options = opt;
    if ~isempty(opt.OutFile)
        try
            writetable(TS, opt.OutFile, 'Sheet', 'after bout ends');
            writetable(TA, opt.OutFile, 'Sheet', 'per animal');
            if ~isempty(RB), writetable(RB, opt.OutFile, 'Sheet', 'minutes'); end
            writetable(TE, opt.OutFile, 'Sheet', 'events');
            fprintf('Saved %s\n', opt.OutFile);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
end


% =========================================================================
function [bs, be] = bouts(rest, gap, t, minS)
    n = numel(rest); bs = []; be = []; k = 1; dtm = median(diff(t));
    while k <= n
        if ~rest(k), k = k + 1; continue; end
        e = k;
        while e < n && rest(e + 1) && ~gap(e + 1), e = e + 1; end
        if t(e) - t(k) + dtm >= minS, bs(end + 1) = k; be(end + 1) = e; end %#ok<AGROW>
        k = e + 1;
    end
end

function [y, Xp, W, grp] = lagDesign(TB, L)
% next-bin rest ~ own rest in the previous L bins + wakes in the previous L bins
    y = []; Xp = []; W = []; grp = [];
    key = strcat(TB.animal, '|', TB.phase, '|', TB.session);
    [uk, ~, gi] = unique(key);
    for g = 1:numel(uk)
        m = find(gi == g); [b, o] = sort(TB.bin(m)); m = m(o);
        for k = L + 1:numel(m)
            if b(k) - b(k - L) ~= L, continue; end                  % consecutive bins only
            prev = m(k - L:k - 1);
            y(end + 1, 1) = TB.rest(m(k)); %#ok<AGROW>
            Xp(end + 1, :) = TB.rest(prev)'; %#ok<AGROW>
            W(end + 1, 1) = sum(TB.woken(prev)); %#ok<AGROW>
            grp(end + 1, 1) = g; %#ok<AGROW>
        end
    end
end

function bw = fitOLS(y, Xp, W, grp)
    ug = unique(grp); G = zeros(numel(y), numel(ug));
    for k = 1:numel(ug), G(:, k) = grp == ug(k); end
    M = [G, Xp, W];
    b = M \ y; bw = b(end);
end

function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end

function p = signTest(d)
    d = d(d ~= 0 & isfinite(d)); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0));
    p = min(1, 2 * sum(arrayfun(@(i) nchoosek(n, i), 0:k)) / 2 ^ n);
end

function spd = speed2s(t, X, Y)
    n = numel(t); spd = nan(size(X));
    lo = zeros(n, 1); hi = lo; j = 1;
    for i = 1:n
        while t(i) - t(j) > 1, j = j + 1; end
        lo(i) = j;
    end
    j = n;
    for i = n:-1:1
        while t(j) - t(i) > 1, j = j - 1; end
        hi(i) = j;
    end
    span = t(hi) - t(lo);
    ok = span >= 1.5 & span <= 2.5;
    d = hypot(X(hi, :) - X(lo, :), Y(hi, :) - Y(lo, :));
    spd(ok, :) = d(ok, :) ./ span(ok);
end
