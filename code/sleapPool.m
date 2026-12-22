function P = sleapPool(Ws, varargin)
%SLEAPPOOL  Pool the wall-following / position results (sleapWall) and,
%optionally, the rest results (sleapIndividuals) of several sessions of the
%SAME group (e.g. consecutive days).
%
%   A1 = sleapIndividuals(...day 1...);  W1 = sleapWall(A1);
%   A2 = sleapIndividuals(...day 2...);  W2 = sleapWall(A2);
%   P  = sleapPool({W1, W2}, 'A', {A1, A2}, 'Names', {'23 Jul', '24 Jul'})
%   P  = sleapPool({W1, W2}, 'A', {A1, A2}, 'MatchAnimals', true)
%
%   The same animals are measured in every session, so animal-sessions are
%   not independent. Two levels are reported:
%     - per session: each metric dark vs light, and how many animals go the
%       same way (consistency across days; also shows trends over days)
%     - across animals: only with 'MatchAnimals', true, i.e. when the track
%       names mean the same animal in every session (ask whoever proofread).
%       Each animal's dark-light difference is averaged over sessions, then
%       a sign test across animals. A body-size table per name and session
%       checks the match: a name's size should be similar every day
%       (allowing for growth), and the size order of the animals the same.
%     - pooled over animal-sessions: shown for orientation only; its p value
%       overstates the evidence (the same animals counted repeatedly).
%   Position analyses (density maps, distance from the wall) are averaged
%   over sessions in jar-radius units. The light-along-the-wall test
%   combines the sessions: mean correlation, against a null in which each
%   session's animal profile is rotated independently.
%
%   Options
%     'A'             cell of sleapIndividuals outputs, same order as Ws
%                     (adds rest %, bouts, speed)
%     'Names'         session names (default session1, session2, ...)
%     'MatchAnimals'  true if the names are the same animals in every session
%     'NShuffle'      default 1000
%     'OutFile'       xlsx (default sleap_pooled.xlsx in the current folder)
%     'Plot'          default true

    p = inputParser;
    p.addParameter('A', {});
    p.addParameter('Names', {});
    p.addParameter('MatchAnimals', false);
    p.addParameter('NShuffle', 1000);
    p.addParameter('OutFile', fullfile(pwd, 'sleap_pooled.xlsx'));
    p.addParameter('Plot', true);
    p.parse(varargin{:});
    rng(1);   % fixed seed: shuffle/rotation P values are the same in every run
    opt = p.Results;
    nS = numel(Ws);
    names = opt.Names;
    if isempty(names), names = arrayfun(@(k) sprintf('session%d', k), 1:nS, 'UniformOutput', false); end
    for k = 1:nS
        if ~isfield(Ws{k}, 'sample') || ~isfield(Ws{k}.sample, 'ph')
            error('sleapPool:old', 'Session %d: rerun the current sleapWall (W lacks the per-sample data).', k);
        end
    end
    un = Ws{1}.unit;

    % ---- body size per name and session (identity check) --------------------------
    allLab = {};
    for k = 1:nS, allLab = [allLab, Ws{k}.labels(~ismember(Ws{k}.labels, allLab))]; end %#ok<AGROW>
    allLab = sort(allLab);
    SZ = nan(numel(allLab), nS);
    for k = 1:nS
        [tf, loc] = ismember(Ws{k}.labels, allLab);
        if isfield(Ws{k}, 'sizeMm'), SZ(loc(tf), k) = Ws{k}.sizeMm(tf); end
    end
    fprintf('BODY SIZE per name and session (tectum-gut, %s) - with MatchAnimals the same name must be the same animal:\n', un);
    fprintf('  %-10s', 'name'); fprintf(' %10s', names{:}); fprintf('\n');
    for i = 1:numel(allLab)
        fprintf('  %-10s', allLab{i}); fprintf(' %10.2f', SZ(i, :)); fprintf('\n');
    end
    if nS > 1 && all(isfinite(SZ(:)))
        rk = zeros(size(SZ));
        for k = 1:nS, [~, o] = sort(SZ(:, k)); rk(o, k) = 1:numel(o); end
        same = all(rk == rk(:, 1), 2);
        fprintf('  size rank the same in every session for %d of %d names', sum(same), numel(allLab));
        if opt.MatchAnimals && ~all(same)
            fprintf(' - CHECK: %s change rank (fine for animals of similar size, suspicious for distinct ones)', ...
                    strjoin(allLab(~same), ', '));
        end
        fprintf('\n');
    end

    % ---- per-animal metrics ------------------------------------------------------------
    metr = {'nearWallPct', 'near wall %'; 'nearWallMovingPct', 'near wall % (moving)'; ...
            'centreCrossingsPerHour', 'centre crossings /h'; 'reversalsPerHour', 'direction reversals /h'; ...
            'lapsPerHour', 'laps /h'; 'clockwisePct', 'clockwise %'; '#7', ['distance from wall (' un ')']};
    restM = {'restPercent', 'rest %'; 'medianBoutS', 'median rest bout (s)'; 'boutsPerHour', 'rest bouts /h'; ...
             '#speed', ['mean speed (' un '/s)']};
    rows = {};                                       % session, animal, metric, dark, light
    for k = 1:nS
        rows = [rows; longRows(Ws{k}.perAnimal, metr, names{k})]; %#ok<AGROW>
        if numel(opt.A) >= k && ~isempty(opt.A{k})
            TA = opt.A{k}.perAnimal;
            if any(strcmp(TA.Properties.VariableNames, 'meanSpeedMmS')), sp = 'meanSpeedMmS'; else, sp = 'meanSpeedPxS'; end
            rm = restM; rm{4, 1} = sp;
            rows = [rows; longRows(TA, rm, names{k})]; %#ok<AGROW>
        end
    end
    TL = cell2table(rows, 'VariableNames', {'session', 'animal', 'metric', 'dark', 'light'});
    mlist = unique(TL.metric, 'stable');
    fprintf('\nDARK vs LIGHT per session (mean of animals; n = animals higher in the dark)\n');
    fprintf('  %-26s', 'metric');
    for k = 1:nS, fprintf(' | %-24s', names{k}); end
    if opt.MatchAnimals, fprintf(' | across animals (mean over sessions)'); else, fprintf(' | pooled animal-sessions (orientation only)'); end
    fprintf('\n');
    rowsS = {};
    for q = 1:numel(mlist)
        fprintf('  %-26s', mlist{q});
        for k = 1:nS
            m = strcmp(TL.metric, mlist{q}) & strcmp(TL.session, names{k});
            d = TL.dark(m); l = TL.light(m); ok = isfinite(d) & isfinite(l);
            if ~any(ok), fprintf(' | %-24s', '-'); continue; end
            fprintf(' | %7.1f vs %7.1f (%d/%d)', mean(d(ok)), mean(l(ok)), sum(d(ok) > l(ok)), sum(ok));
            rowsS(end + 1, :) = {mlist{q}, names{k}, mean(d(ok)), mean(l(ok)), sum(d(ok) > l(ok)), sum(ok)}; %#ok<AGROW>
        end
        m = strcmp(TL.metric, mlist{q});
        dd = TL.dark(m) - TL.light(m); an = TL.animal(m); ok = isfinite(dd);
        if opt.MatchAnimals
            ua = unique(an(ok)); da = zeros(1, numel(ua));
            for i = 1:numel(ua), da(i) = mean(dd(ok & strcmp(an, ua{i}))); end
            fprintf(' | higher in the dark in %d of %d animals (p = %.2g)', sum(da > 0), numel(da), signTest(da));
        else
            fprintf(' | %d of %d higher in the dark (p = %.2g, overstated)', sum(dd(ok) > 0), sum(ok), signTest(dd(ok)));
        end
        fprintf('\n');
    end
    TSm = cell2table(rowsS, 'VariableNames', {'metric', 'session', 'darkMean', 'lightMean', 'nHigherInDark', 'nAnimals'});
    if ~opt.MatchAnimals
        fprintf(['  Without matched animals, the evidence is the consistency across sessions: the same direction ', ...
                 'on every day, in most animals.\n']);
    end

    % ---- rest spots: do they move more across a switch than within a phase? -------
    rowsR = {};
    for k = 1:nS
        T = Ws{k}.restSpotShifts;
        if isempty(T) || height(T) == 0, continue; end
        for a = unique(T.animal)'
            m = strcmp(T.animal, a{1});
            sw = strcmp(T.comparison(m), 'across a switch'); sh = T.shiftDeg(m); pv = T.p(m);
            if ~any(sw) || all(sw), continue; end
            rowsR(end + 1, :) = {names{k}, a{1}, mean(sh(sw)), mean(sh(~sw)), sum(pv(sw) < 0.05), sum(sw), ...
                                 sum(pv(~sw) < 0.05), sum(~sw)}; %#ok<AGROW>
        end
    end
    TR = table();
    if ~isempty(rowsR)
        TR = cell2table(rowsR, 'VariableNames', {'session', 'animal', 'shiftAcrossSwitchDeg', 'shiftSamePhaseDeg', ...
                                                  'sigAcross', 'nAcross', 'sigSame', 'nSame'});
        d = TR.shiftAcrossSwitchDeg - TR.shiftSamePhaseDeg;
        fprintf('\nREST SPOTS: shift across a light switch vs within the same phase (control)\n');
        fprintf('  mean shift across switches %.0f deg vs same phase %.0f deg; larger across in %d of %d animal-sessions\n', ...
                mean(TR.shiftAcrossSwitchDeg), mean(TR.shiftSamePhaseDeg), sum(d > 0), numel(d));
        fprintf('  significant shifts: %d of %d across switches vs %d of %d within a phase\n', sum(TR.sigAcross), ...
                sum(TR.nAcross), sum(TR.sigSame), sum(TR.nSame));
        if opt.MatchAnimals
            ua = unique(TR.animal); da = zeros(1, numel(ua));
            for i = 1:numel(ua), da(i) = mean(d(strcmp(TR.animal, ua{i}))); end
            fprintf('  across animals: larger across a switch in %d of %d (p = %.2g)\n', sum(da > 0), numel(da), signTest(da));
        end
    end

    % ---- light along the wall, combined over sessions --------------------------------
    tests = {2, 'bV', 'rest light vs visible light'; 1, 'bD', 'rest dark vs infrared'; ...
             4, 'bV', 'swim light vs visible light'; 3, 'bD', 'swim dark vs infrared'};
    rowsL = {};
    haveL = cellfun(@(w) isfield(w, 'light') && ~isempty(w.light), Ws);
    if any(haveL)
        fprintf('\nLIGHT ALONG THE WALL, sessions combined (null: each session''s profile rotated independently)\n');
        for q = 1:size(tests, 1)
            r = nan(1, nS);
            for k = find(haveL), r(k) = corrC(Ws{k}.light.occ(tests{q, 1}, :), Ws{k}.light.(tests{q, 2})); end
            ok = isfinite(r); obs = mean(r(ok)); cnt = 0;
            for s = 1:opt.NShuffle
                rs = zeros(1, sum(ok)); ii = 0;
                for k = find(ok)
                    ii = ii + 1; o = Ws{k}.light.occ(tests{q, 1}, :);
                    rs(ii) = corrC(circshift(o, randi(numel(o) - 1)), Ws{k}.light.(tests{q, 2}));
                end
                cnt = cnt + (abs(mean(rs)) >= abs(obs));
            end
            pv = (1 + cnt) / (1 + opt.NShuffle);
            fprintf('  %-30s mean r = %+.2f (p = %.3f); per session: %s\n', tests{q, 3}, obs, pv, ...
                    strjoin(arrayfun(@(x) sprintf('%+.2f', x), r(ok), 'UniformOutput', false), ', '));
            rowsL(end + 1, :) = {tests{q, 3}, obs, pv, mat2str(round(r(ok) * 100) / 100)}; %#ok<AGROW>
        end
        fprintf('  (assumes the light falls the same way on the wall in every session; check the light maps)\n');
    end
    TLi = table();
    if ~isempty(rowsL), TLi = cell2table(rowsL, 'VariableNames', {'comparison', 'meanR', 'p', 'perSession'}); end

    % ---- direction agreement per session ------------------------------------------------
    fprintf('\nDIRECTION AGREEMENT per session (observed vs shifted timelines):\n');
    for k = 1:nS
        G = Ws{k}.direction;
        for i = 1:height(G)
            fprintf('  %-12s %-6s %3.0f%% vs %3.0f%% (p = %.3g)\n', names{k}, G.phase{i}, G.sameDirectionPct(i), ...
                    G.shiftedPct(i), G.p(i));
        end
    end

    % ---- output -------------------------------------------------------------------------
    P.long = TL; P.bySession = TSm; P.restSpots = TR; P.light = TLi; P.sizes = SZ; P.names = names; P.labels = allLab;
    try
        writetable(TSm, opt.OutFile, 'Sheet', 'by session');
        writetable(TL, opt.OutFile, 'Sheet', 'per animal');
        if ~isempty(TR), writetable(TR, opt.OutFile, 'Sheet', 'rest spots'); end
        if ~isempty(TLi), writetable(TLi, opt.OutFile, 'Sheet', 'light'); end
        writetable(array2table(SZ, 'VariableNames', matlab.lang.makeValidName(names), 'RowNames', allLab), ...
                   opt.OutFile, 'Sheet', 'sizes', 'WriteRowNames', true);
        fprintf('\nSaved %s\n', opt.OutFile);
    catch err
        fprintf('\nCould not write %s: %s\n', opt.OutFile, err.message);
    end
    if opt.Plot, plotPool(Ws, TL, names, un); end
end


% =========================================================================
function rows = longRows(T, metr, sess)
    rows = {};
    vn = T.Properties.VariableNames;
    for q = 1:size(metr, 1)
        col = metr{q, 1};
        if col(1) == '#'
            if strcmp(col, '#7'), col = vn{7}; else, continue; end
        end
        if ~any(strcmp(vn, col)), continue; end
        for a = unique(T.animal)'
            md = strcmp(T.animal, a{1}) & strcmp(T.phase, 'dark'); ml = strcmp(T.animal, a{1}) & strcmp(T.phase, 'light');
            if ~any(md) || ~any(ml), continue; end
            rows(end + 1, :) = {sess, a{1}, metr{q, 2}, T.(col)(find(md, 1)), T.(col)(find(ml, 1))}; %#ok<AGROW>
        end
    end
end


function r = corrC(u, v)
    u = u(:); v = v(:);
    r = sum((u - mean(u)) .* (v - mean(v))) / sqrt(sum((u - mean(u)) .^ 2) * sum((v - mean(v)) .^ 2));
end


function p = signTest(d)
    d = d(d ~= 0 & isfinite(d)); n = numel(d);
    if n == 0, p = NaN; return; end
    k = min(sum(d > 0), sum(d < 0)); p = 0;
    for i = 0:k, p = p + nchoosek(n, i); end
    p = min(1, 2 * p / 2 ^ n);
end


function plotPool(Ws, TL, names, un)
    nS = numel(Ws);
    f = figure('Color', 'w', 'Name', 'Pooled sessions', 'Position', [60 40 1350 880]);
    ed = linspace(-1.05, 1.05, 90); ang = linspace(0, 2 * pi, 200);
    phName = {'dark', 'light'};
    % 1-2 density maps averaged over sessions (jar-radius units)
    for phs = [1 0]
        H = zeros(numel(ed) - 1);
        for k = 1:nS
            S = Ws{k}.sample; m = repmat(S.ph == phs, 1, size(S.xn, 2)) & isfinite(S.xn);
            Hk = hist2_(double(S.xn(m)), double(S.yn(m)), ed);
            H = H + Hk / max(sum(Hk(:)), 1) / nS;
        end
        ax = subplot(2, 3, 2 - phs, 'Parent', f);
        imagesc(ax, ed, ed, log10(H' + 1e-6)); axis(ax, 'image'); hold(ax, 'on');
        plot(ax, cos(ang), sin(ang), 'w-');
        colormap(ax, hot); caxis(ax, [-5 max(-2, log10(max(H(:))))]); set(ax, 'XTick', [], 'YTick', []);
        title(ax, sprintf('%s: where the animals are (%d sessions)', phName{phs + 1}, nS));
    end
    % 3 distance from the wall, averaged over sessions
    ax = subplot(2, 3, 3, 'Parent', f); hold(ax, 'on');
    cols = {[0.1 0.3 0.8], [0.9 0.6 0.1]}; hh = []; lg = {};
    edd = linspace(0, 40, 61);
    for phs = [0 1]
        for st = 1:2
            c = zeros(1, numel(edd) - 1);
            for k = 1:nS
                S = Ws{k}.sample; P = repmat(S.ph == phs, 1, size(S.dWall, 2));
                if st == 1, m = P & S.resting; else, m = P & S.moving; end
                v = S.dWall(m); ck = histc_(v, edd); c = c + ck / max(sum(ck), 1) / nS;
            end
            ls = ternary(st == 1, '-', '--');
            hh(end + 1) = plot(ax, (edd(1:end - 1) + edd(2:end)) / 2, c, ls, 'Color', cols{phs + 1}, 'LineWidth', 1.5); %#ok<AGROW>
            lg{end + 1} = sprintf('%s, %s', phName{phs + 1}, ternary(st == 1, 'resting', 'moving')); %#ok<AGROW>
        end
    end
    set(ax, 'YScale', 'log'); xlabel(ax, sprintf('distance from the wall (%s)', un)); ylabel(ax, 'fraction of time');
    legend(ax, hh, lg, 'Location', 'northeast'); title(ax, 'Distance from the wall (mean of sessions)'); box(ax, 'on');
    % 4-6 paired dark/light per animal-session for three key metrics
    keys = {'near wall %', 'centre crossings /h', 'rest %'};
    if ~any(strcmp(TL.metric, 'rest %')), keys{3} = 'direction reversals /h'; end
    sc = lines(nS);
    for q = 1:3
        ax = subplot(2, 3, 3 + q, 'Parent', f); hold(ax, 'on');
        hs = gobjects(1, nS);
        for k = 1:nS
            m = strcmp(TL.metric, keys{q}) & strcmp(TL.session, names{k});
            d = TL.dark(m); l = TL.light(m);
            for i = 1:numel(d)
                hs(k) = plot(ax, [1 2] + (k - (nS + 1) / 2) * 0.06, [l(i) d(i)], '-o', 'Color', sc(k, :), ...
                             'MarkerFaceColor', sc(k, :), 'MarkerSize', 4);
            end
        end
        set(ax, 'XTick', [1 2], 'XTickLabel', {'light', 'dark'}); xlim(ax, [0.6 2.4]);
        ylabel(ax, keys{q}); title(ax, [keys{q} ' (line = one animal in one session)']); box(ax, 'on');
        ok = isgraphics(hs);
        if q == 1 && any(ok), legend(ax, hs(ok), names(ok), 'Location', 'best', 'Interpreter', 'none'); end
    end
end


function H = hist2_(x, y, ed)
    n = numel(ed) - 1;
    ix = floor((x - ed(1)) / (ed(2) - ed(1))) + 1; iy = floor((y - ed(1)) / (ed(2) - ed(1))) + 1;
    ok = ix >= 1 & ix <= n & iy >= 1 & iy <= n;
    H = accumarray([ix(ok), iy(ok)], 1, [n n]);
end


function c = histc_(v, ed)
    c = zeros(1, numel(ed) - 1);
    for i = 1:numel(ed) - 1, c(i) = sum(v >= ed(i) & v < ed(i + 1)); end
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end
