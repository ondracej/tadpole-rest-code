function R = groupInteractionsFree(src, varargin)
%GROUPINTERACTIONSFREE  Do passing neighbours wake resting animals, and more
%so in the dark? Identity-free version of sleapInteractions, for positions
%whose labels are not reliable (DeepLabCut, unproofread SLEAP).
%
%   DeepLabCut (converted .analysis.h5 + video start times, as dlcGroupRest):
%   R = groupInteractionsFree('G:\Tadpoles\DLC_h5_unfiltered', 'Starts', st52, 'Files', '^2019', ...
%                             'PxPerMm', px52, 'Name', '5-2')
%   Identity-tracked SLEAP, labels ignored (calibration against sleapInteractions):
%   R = groupInteractionsFree({A1, A2x}, 'Name', '6-1 (labels ignored)')
%
%   Without labels, a RESTING SPOT is a place where some detection stays
%   within 'RestMm' from frame to frame (linked frame by frame; a one-frame
%   miss is bridged) and that is still by the rest test of dlcGroupRest
%   (some detection within RestMm 1 s before and 1 s after). Its age = how
%   long it has been occupied and still.
%   APPROACH: a MOVING detection (no detection within RestMm of it 1 s
%   earlier) comes within 'ApproachMm' of a resting spot (age >= 'MinRestS')
%   that had no other detection within ApproachMm for the previous 'PreS' s.
%   WOKE: 'WinS' s later the spot is empty (no detection within 'WakeMm' in
%   the last two frames of the window), with at least as many detections in
%   the frame as at the approach (a missed animal would look like waking).
%   The approacher stopping on the spot counts as "not woken", so swaps
%   can only hide wakes, not create them.
%   BASELINE: every 1 s, resting spots with no other detection within
%   2 x ApproachMm from PreS before to WinS after; same test.
%   Output as sleapInteractions: woken / expected from the baseline of the
%   same phase and spot age, share woken beyond baseline, per phase, age and
%   closest distance; and per video (consistency across the night).
    p = inputParser;
    p.addParameter('Starts', {});
    p.addParameter('Files', '');
    p.addParameter('FrameRate', 2);
    p.addParameter('PxPerMm', []);
    p.addParameter('RestMm', 2.5);
    p.addParameter('ApproachMm', 5);
    p.addParameter('WakeMm', 3);
    p.addParameter('PreS', 2);
    p.addParameter('WinS', 5);
    p.addParameter('MinRestS', 3);
    p.addParameter('AgeBinsS', [3 10 30 120 Inf]);
    p.addParameter('LightsOff', '20:38');
    p.addParameter('LightsOn', '08:31');
    p.addParameter('Name', '');
    p.addParameter('OutFile', '');
    p.parse(varargin{:}); opt = p.Results;
    phN = {'dark', 'light'};
    EV = cell(0, 7); BA = cell(0, 4);        % phase, age, woke, closest, unit, nearMoving, clock | phase, age, woke, unit
    units = sources(src, opt);
    for u = 1:numel(units)
        U = units{u};
        [ev, ba] = coreEvents(U.t, U.X, U.Y, U.dark, U.pxmm, opt);
        if ~isempty(ev), EV = [EV; [phN(1 + ev(:, 1))', num2cell(ev(:, 2:4)), repmat({U.name}, size(ev, 1), 1), num2cell(ev(:, 5)), num2cell(U.t0 + ev(:, 6) / 86400)]]; end %#ok<AGROW>
        if ~isempty(ba), BA = [BA; [phN(1 + ba(:, 1))', num2cell(ba(:, 2:3)), repmat({U.name}, size(ba, 1), 1)]]; end %#ok<AGROW>
        fprintf('  %-40s %6.1f h, %5d approaches, %6d baseline samples\n', U.name, (U.t(end) - U.t(1)) / 3600, ...
                size(ev, 1), size(ba, 1));
    end
    TE = cell2table(EV, 'VariableNames', {'phase', 'ageS', 'woke', 'approachMm', 'unit', 'approachSpeedMmS', 'clock'});   % clock: date number of the pass
    TB = cell2table(BA, 'VariableNames', {'phase', 'ageS', 'woke', 'unit'});
    edges = opt.AgeBinsS;
    TE.ageBin = discretize(TE.ageS, edges); TB.ageBin = discretize(TB.ageS, edges);
    pB = nan(2, numel(edges) - 1); nB = pB;
    for q = 1:2
        for a = 1:numel(edges) - 1
            m = strcmp(TB.phase, phN{q}) & TB.ageBin == a; nB(q, a) = sum(m);
            if nB(q, a) >= 20, pB(q, a) = mean(TB.woke(m)); end
        end
    end
    TE.pBaseline = nan(height(TE), 1);
    for r = 1:height(TE)
        q = find(strcmp(phN, TE.phase{r})); a = TE.ageBin(r);
        if isfinite(a), TE.pBaseline(r) = pB(q, a); end
    end
    ok = isfinite(TE.pBaseline);
    addRow = @(lbl, m) rowStats(lbl, TE.woke(m), TE.pBaseline(m));
    rows = {};
    rows(end + 1, :) = addRow('all', ok);
    for q = 1:2, rows(end + 1, :) = addRow(phN{q}, ok & strcmp(TE.phase, phN{q})); end %#ok<AGROW>
    for q = 1:2
        for a = 1:numel(edges) - 1
            rows(end + 1, :) = addRow(sprintf('%s, resting %g-%g s', phN{q}, edges(a), edges(a + 1)), ...
                                      ok & strcmp(TE.phase, phN{q}) & TE.ageBin == a); %#ok<AGROW>
        end
    end
    dEd = [0 opt.ApproachMm * [0.4 0.7 1]];
    for q = 1:2
        for a = 1:3
            rows(end + 1, :) = addRow(sprintf('%s, %.1f-%.1f mm at approach', phN{q}, dEd(a), dEd(a + 1)), ...
                ok & strcmp(TE.phase, phN{q}) & TE.approachMm >= dEd(a) & TE.approachMm < dEd(a + 1)); %#ok<AGROW>
        end
    end
    TS = cell2table(rows, 'VariableNames', {'subset', 'approaches', 'woke', 'pWake', 'pBaseline', 'pAttributable', ...
                    'expectedWakes', 'ratioObsExp', 'pPoisson'});
    % per unit (video): dark and light
    un = unique(TE.unit, 'stable'); rowsU = cell(0, 10);
    for k = 1:numel(un)
        for q = 1:2
            m = ok & strcmp(TE.unit, un{k}) & strcmp(TE.phase, phN{q});
            if sum(m) < 5, continue; end
            r = addRow('', m); rowsU(end + 1, :) = [un(k), phN(q), r(2:end)]; %#ok<AGROW>
        end
    end
    TU = cell2table(rowsU, 'VariableNames', {'unit', 'phase', 'approaches', 'woke', 'pWake', 'pBaseline', ...
                    'pAttributable', 'expectedWakes', 'ratioObsExp', 'pPoisson'});
    rowsB = {};
    for q = 1:2
        for a = 1:numel(edges) - 1
            rowsB(end + 1, :) = {phN{q}, sprintf('%g-%g', edges(a), edges(a + 1)), nB(q, a), pB(q, a)}; %#ok<AGROW>
        end
    end
    TBs = cell2table(rowsB, 'VariableNames', {'phase', 'restingS', 'baselineSamples', 'pEmptyBaseline'});
    fprintf('\n=== %s: IDENTITY-FREE APPROACH -> WAKE (approach < %g mm; woke = spot empty after %g s) ===\n', ...
            opt.Name, opt.ApproachMm, opt.WinS);
    disp(TBs); disp(TS)
    fprintf('Per video:\n'); disp(TU)
    % dark vs light across videos that have both? (videos are mostly one phase) -> pooled only
    R.events = TE; R.baselineSamples = TB; R.baseline = TBs; R.summary = TS; R.perUnit = TU; R.options = opt;
    if ~isempty(opt.OutFile)
        try
            writetable(TS, opt.OutFile, 'Sheet', 'summary'); writetable(TBs, opt.OutFile, 'Sheet', 'baseline');
            writetable(TU, opt.OutFile, 'Sheet', 'per video'); fprintf('Saved %s\n', opt.OutFile);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
end


% =========================================================================
function units = sources(src, opt)
% one unit per video (DLC) or per session (A structs): t (s), X, Y, dark, pxmm, name
    units = {};
    off = clockFrac(opt.LightsOff); on = clockFrac(opt.LightsOn);
    if iscell(src) && ~isempty(src) && isstruct(src{1})
        for s = 1:numel(src)
            A = src{s};
            for b = 1:numel(A.blocks)
                t = A.blocks(b).t(:); ph = interp1(A.phaseT, double(A.phaseV), t, 'nearest', 'extrap');
                units{end + 1} = struct('t', t, 'X', A.blocks(b).X, 'Y', A.blocks(b).Y, 'dark', ph == 0, ...
                                        'pxmm', A.pxPerMm, 'name', sprintf('session %d', s), 't0', startNum(A)); %#ok<AGROW>
            end
        end
        return
    end
    if isempty(opt.PxPerMm), error('groupInteractionsFree:scale', 'PxPerMm is needed for .h5 folders.'); end
    vs = opt.Starts; if ~iscell(vs), vs = {vs}; end
    names = {}; starts = [];
    for q = 1:numel(vs)
        T = readtable(vs{q}, 'TextType', 'char');
        st = T.start; if ~iscell(st), st = cellstr(st); end
        for r = 1:height(T)
            [~, nm] = fileparts(T.video{r}); names{end + 1} = lower(nm); %#ok<AGROW>
            starts(end + 1) = datenum(st{r}, 'yyyy-mm-dd HH:MM:SS'); %#ok<AGROW>
        end
    end
    F = dir(fullfile(src, '*.analysis.h5'));
    if ~isempty(opt.Files), F = F(~cellfun(@isempty, regexp({F.name}, opt.Files, 'once'))); end
    for k = 1:numel(F)
        nm = lower(regexprep(F(k).name, '\.analysis\.h5$', ''));
        j = find(strcmp(names, nm), 1); if isempty(j), continue; end
        f = fullfile(F(k).folder, F(k).name);
        tr = h5read(f, '/tracks');
        nodes = lower(cellstr(string(h5read(f, '/node_names'))));
        it = find(strcmp(nodes, 'tectum'), 1); if isempty(it), it = 1; end
        X = squeeze(tr(:, it, 1, :)); Y = squeeze(tr(:, it, 2, :));
        mx = squeeze(mean(tr(:, :, 1, :), 2, 'omitnan')); my = squeeze(mean(tr(:, :, 2, :), 2, 'omitnan'));
        X(~isfinite(X)) = mx(~isfinite(X)); Y(~isfinite(Y)) = my(~isfinite(Y));
        tt = ((1:size(X, 1))' - 1) / opt.FrameRate;
        clock = starts(j) + tt / 86400; tod = mod(clock, 1);
        units{end + 1} = struct('t', tt, 'X', X, 'Y', Y, 'dark', tod >= off | tod < on, 'pxmm', opt.PxPerMm, ...
                                'name', regexprep(F(k).name, '\.analysis\.h5$', ''), 't0', starts(j)); %#ok<AGROW>
    end
    if isempty(units), error('groupInteractionsFree:none', 'No file with a start time.'); end
end

function [ev, ba] = coreEvents(t, X, Y, dark, pxmm, opt)
% ev: [isLight, ageS, woke, closestMm, approachSpeedMmS, tS]; ba: [isLight, ageS, woke]
    n = numel(t); dtm = median(diff(t)); fps = 1 / dtm;
    rR = opt.RestMm * pxmm; aR = opt.ApproachMm * pxmm; wR = opt.WakeMm * pxmm;
    lag = max(1, round(1 * fps)); nPre = max(1, round(opt.PreS * fps)); nWin = max(1, round(opt.WinS * fps));
    gapAt = [true; diff(t) > 3 * dtm]; cg = cumsum(gapAt);
    cnt = sum(isfinite(X), 2);
    K = size(X, 2);
    rest = false(n, K); mov = false(n, K); age = zeros(n, K);
    for f = 1 + lag:n - lag
        if cg(f + lag) ~= cg(f - lag), continue; end
        a = find(isfinite(X(f, :))); if isempty(a), continue; end
        okB = cnt(f - lag) >= cnt(f); okC = cnt(f + lag) >= cnt(f);
        for i = a
            db = min(hypot(X(f - lag, :) - X(f, i), Y(f - lag, :) - Y(f, i)), [], 2);
            dc = min(hypot(X(f + lag, :) - X(f, i), Y(f + lag, :) - Y(f, i)), [], 2);
            if okB && okC && db <= rR && dc <= rR, rest(f, i) = true; end
            if okB && db > rR, mov(f, i) = true; end
        end
        % spot age: link to a resting detection within rR at f-1 (or f-2: one-frame miss)
        for i = find(rest(f, :))
            ag = 0;
            for back = 1:2
                g = f - back; if g < 1 || gapAt(g + 1), break; end
                d = hypot(X(g, :) - X(f, i), Y(g, :) - Y(f, i)); d(~rest(g, :)) = Inf;
                [dm, j] = min(d);
                if dm <= rR, ag = age(g, j) + back * dtm; break; end
            end
            age(f, i) = ag;
        end
    end
    ev = zeros(0, 6); ba = zeros(0, 3);
    step = max(1, round(fps));
    for f = 1 + max(nPre, lag):n - nWin
        if cg(f + nWin) ~= cg(f - nPre), continue; end
        for i = find(rest(f, :) & age(f, :) >= opt.MinRestS)
            px = X(f, i); py = Y(f, i);
            dAll = hypot(X(f - nPre:f + nWin, :) - px, Y(f - nPre:f + nWin, :) - py);   % frames x detections
            nIn = sum(dAll <= aR, 2); n2 = sum(dAll <= 2 * aR, 2);
            pre = 1:nPre; at = nPre + 1;
            woke = []; endOK = cnt(f + nWin) >= cnt(f) && cnt(f + nWin - 1) >= cnt(f);
            if endOK
                e1 = min(dAll(end - 1, :)); e2 = min(dAll(end, :));
                woke = e1 > wR && e2 > wR;
            end
            % approach: a moving detection within aR now, nobody else (besides the occupant) before
            dNow = hypot(X(f, :) - px, Y(f, :) - py); dNow(i) = Inf;
            m = find(dNow <= aR & mov(f, :));
            if ~isempty(m) && all(nIn(pre) <= 1) && sum(dNow <= aR) == numel(m) && ~isempty(woke)
                dm = dAll(at:end, :); dm(abs(dm) <= rR) = Inf;            % ignore the occupant's own spot
                cl = min(dm(:)) / pxmm; if ~isfinite(cl), cl = min(dNow(m)) / pxmm; end
                j = m(1); vb = hypot(X(f, j) - X(f - lag, :), Y(f, j) - Y(f - lag, :));
                ev(end + 1, :) = [~dark(f), age(f, i), woke, min(dNow(m)) / pxmm, min(vb) / pxmm, t(f)]; %#ok<AGROW>
                continue
            end
            % baseline (every 1 s): nobody else within 2 aR from PreS before to WinS after
            if mod(f, step) == 0 && all(n2 <= 1) && ~isempty(woke)
                ba(end + 1, :) = [~dark(f), age(f, i), woke]; %#ok<AGROW>
            end
        end
    end
end

function r = rowStats(lbl, w, pb)
    n = numel(w); o = sum(w); ex = sum(pb);
    pw = o / max(1, n); pbm = ex / max(1, n);
    if n == 0, pw = NaN; pbm = NaN; end
    r = {lbl, n, o, pw, pbm, (pw - pbm) / (1 - pbm), ex, o / ex, poissUpper(o, ex)};
end

function p = poissUpper(k, lam)
    if ~isfinite(lam) || lam <= 0, p = NaN; return; end
    if k <= 0, p = 1; else, p = gammainc(lam, k); end
end

function t0 = startNum(A)
% session start as a date number (StartTime may be stored as a number, a datetime or text)
    v = A.options.StartTime;
    if isnumeric(v), t0 = v; elseif isa(v, 'datetime'), t0 = datenum(v);
    else, try, t0 = datenum(char(v), 'yyyy-mm-dd HH:MM:SS'); catch, t0 = datenum(char(v)); end
    end
end

function f = clockFrac(s)
    v = sscanf(s, '%d:%d'); f = (v(1) * 60 + v(2)) / 1440;
end
