function F = paperFigures(S, varargin)
%PAPERFIGURES  Figures 1-6 of the tadpole rest paper, made from the structs
%   that TadpoleSessionRun.m already produces. Nothing is recomputed from the
%   videos; every panel reads the tables and per-sample data in these structs.
%
%   S = struct('A1', A1, 'A2e', A2e, 'A2m', A2m, 'W1', W1, 'W2e', W2e, ...
%              'I61', I61, 'L61', L61, 'R52d', R52d, ...
%              'I52f', I52f, 'I61f', I61f, 'I104f', I104f);
%   paperFigures(S)                          % all figures
%   paperFigures(S, 'Figs', 6, 'OutDir', d)  % one figure, saved in folder d
%
%   Fields of S (missing fields skip the panels that need them):
%     A1, A2e, A2m   sleapIndividuals: 6-animal group, session 1; session 2
%     A10            optional: 10-animal group 4, 31 Jul - 1 Aug (identity-free, Fig. 5)
%     A1n            optional: session 1, middle of the night (videos 030-047,
%                    not proofread; used only identity-free, Fig. 5)
%                    evening + first hours of darkness; session 2 late night +
%                    morning (section 2b / 2d2)
%     W1, W2e        sleapWall for A1 and A2e (sections 2c / 2d2)
%     I61            sleapInteractions({A1, A2x})          (section 2g)
%     L61            sleapLeaders({A1, A2x})               (section 2g)
%     H61            optional: sleapBoutHazards({A1, A2x}) (Fig. 6H, rest-bout ends)
%     WS             optional: readtable('wallShare_groupR.xlsx', 'Sheet', 'summary') (Fig. 4F)
%     R52d           dlcGroupRest, 5-animal group 2        (section 9d)
%     I52f, I61f, I104f  groupInteractionsFree: 5-animal group 2, 6-animal
%                    group with labels ignored, 10-animal group 4
%     P102, P105, P104, P61, P51, P52, P54  nightProfile: still fraction by hour
%                    after lights-off, groups 10-A, 10-B, 10-C, 6-A, 5-A, 5-B, 5-C
%                    (Fig. 1; any may be left out; more than 4 groups go in two rows)
%     Q3             scoreEvents(..., 'Mode', 'analyze', 'LightsOff', ...):
%                    manual scoring of the 3-animal group (Fig. 2; uses
%                    Q3.byHour)
%
%   Options
%     'Figs'        which figures (default [1 2 3 4 5 6]; a figure whose
%                   fields are missing is skipped)
%     'ExcludedWindow' Fig. 5: clock window excluded from the analyses of session 2
%                   ([20.8 21.83] = 20:48-21:50). With S.A2 (session 2 without exclusion)
%                   given, session 2 is drawn from A2 for display, the window is shaded and the
%                   hours that contain it are marked with *; without S.A2 it is left out.
%     'HourlyBands' Fig. 5: draw the spread across the 5-min bins of each hour as a band
%                   (default false: each line is one group and night, without replicates)
%     'MinNights'   Fig. 1: hours with fewer nights than this show only the single
%                   nights (grey), no mean (default 2)
%     'MarkFirstNight' Fig. 1 panels: draw the first night of each group (the night after the
%                   animals were placed in the jar) dashed (default true)
%     'Fig1Zero'    Fig. 1 x-axis: 'lightsOn' (default; 0 = lights-on, the night on the left and
%                   the following day on the right) or 'lightsOff' (0 = lights-off, light phase left)
%     'Fig1Style'   Fig. 1: 'panels' (default; one column per group, single nights in grey)
%                   or 'overlay' (all groups on one axis, one colour per group: (A) still,
%                   (B) change from the group's first 3 h of darkness, (C) detections per
%                   sample / group size); saved as Fig1_overlay
%     'Fig2Names'   labels of the scored nights in Fig. 2, in the order of
%                   the scores files (default {'First night', 'Latest night'})
%     'OutDir'      folder for the figure files (default: none, not saved)
%     'LightsOff'   clock hour of lights-off (default 20 + 38/60)
%     'LightsOn'    clock hour of lights-on (default 8 + 31/60)
%     'PassHours'   tracked hours and animals for the pass rates of Fig. 6F,
%                   rows 5-animal group 2, 6-animal group, 10-animal group 4
%                   (default [17.6 5; 20.7 6; 9.3 10])
%     'FontSize'    (default 7, as printed at JEB column width)
%     'Formats'     files to write in OutDir: any of 'pdf' (vector), 'png' (300 dpi),
%                   'eps' (colour EPS, as print -depsc) (default all three)
%
%   Figures 1 and 2 use the outputs of nightProfile (automatic analysis) and
%   of scoreEvents (manual scoring); see section 14 of TadpoleSessionRun.m.
%   Fig. S1 (rest places and light) is the figure that sleapWall draws itself.

    p = inputParser;
    p.addParameter('Figs', [1 2 3 4 5 6]);
    p.addParameter('Fig2Names', {'First night', 'Latest night'});
    p.addParameter('MinNights', 2);
    p.addParameter('MarkFirstNight', true);                      % Fig. 1 panels: first night after placement dashed
    p.addParameter('Fig1Zero', 'lightsOn');                      % Fig. 1 x-axis: 0 = 'lightsOn' (night left, day after right) or 'lightsOff'
    p.addParameter('Fig1Style', 'panels');                       % 'panels' (one column per group) or 'overlay' (all groups on one axis)
    p.addParameter('HourlyBands', false);
    p.addParameter('ExcludedWindow', [20 + 48/60, 21 + 50/60]);   % clock hours, 6-animal group, 24 Jul (experimenter in room)
    p.addParameter('OutDir', '');
    p.addParameter('LightsOff', 20 + 38 / 60);
    p.addParameter('LightsOn', 8 + 31 / 60);
    p.addParameter('PassHours', [17.6 5; 27.9 6; 20.6 10]);   % 6-A incl. the middle of the first night (A1n)
    p.addParameter('FontSize', 7);
    p.addParameter('Formats', {'pdf', 'png', 'eps'});
    p.parse(varargin{:});
    opt = p.Results;
    if ~isempty(opt.OutDir) && ~exist(opt.OutDir, 'dir'), mkdir(opt.OutDir); end

    C.dark = [0.20 0.25 0.55];  C.light = [0.93 0.60 0.10];
    C.grey = [0.6 0.6 0.6];     C.shade = [0.88 0.88 0.92];
    C.null = [0.75 0.75 0.75];
    C.animals = lines(6);
    F = struct();

    for k = opt.Figs(:)'
        switch k
            case 1
                if strcmpi(opt.Fig1Style, 'overlay'), F.fig1 = fig1overlay(S, opt, C); else, F.fig1 = fig1(S, opt, C); end
            case 2, F.fig2 = fig2(S, opt, C);
            case 3, F.fig3 = fig3(S, opt, C);
            case 4, F.fig4 = fig4(S, opt, C);
            case 5, F.fig5 = fig5(S, opt, C);
            case 6, F.fig6 = fig6(S, opt, C);
            otherwise, warning('paperFigures:fig', 'No figure %d here.', k); continue
        end
        f = F.(sprintf('fig%d', k));
        if isempty(f), continue; end
        if ~isempty(opt.OutDir) && isgraphics(f)
            base = fullfile(opt.OutDir, sprintf('Fig%d', k));
            if k == 1 && strcmpi(opt.Fig1Style, 'overlay'), base = [base '_overlay']; end
            for fmt = opt.Formats(:)'
                switch lower(fmt{1})
                    case 'pdf', exportgraphics(f, [base '.pdf'], 'ContentType', 'vector');
                    case 'png', exportgraphics(f, [base '.png'], 'Resolution', 300);
                    case {'eps', 'epsc'}                             % colour EPS (same as print -depsc), fonts kept as text
                        set(f, 'Renderer', 'painters');
                        print(f, [base '.eps'], '-depsc', '-painters');
                    otherwise, warning('paperFigures:fmt', 'Unknown format %s.', fmt{1});
                end
            end
            fprintf('Saved %s (%s)\n', base, strjoin(opt.Formats, ', '));
        end
    end
end


%% ===== Figure 1: still fraction by hour after lights-off (tracking-free) =====
function f = fig1(S, opt, C)
    G = {'P102', 'Group 10-A', 10; 'P105', 'Group 10-B', 10; 'P104', 'Group 10-C', 10; 'P61', 'Group 6-A', 6; ...
         'P51', 'Group 5-A', 5; 'P52', 'Group 5-B', 5; 'P54', 'Group 5-C', 5};
    G = G(isfield(S, G(:, 1)'), :);
    if isempty(G), warning('paperFigures:fig1', 'Fig. 1 needs nightProfile outputs (S.P102, P105, P104, P61, P51, P52, P54).'); f = []; return; end
    nG = size(G, 1); nc = min(nG, 4); nBlk = ceil(nG / nc);    % up to 4 groups per row; still above detections
    f = newFig(min(6 * nc + 1, 18.3), 9 * nBlk, opt);          % JEB page width at most 18.3 cm
    T = tiledlayout(f, 2 * nBlk, nc, 'TileSpacing', 'compact', 'Padding', 'loose');   % room for the panel letters
    for g = 1:nG
        blk = floor((g - 1) / nc); col = mod(g - 1, nc) + 1;
        tStill = 2 * blk * nc + col; tDet = (2 * blk + 1) * nc + col;
        nInBlk = min(nc, nG - blk * nc); first = 2 * blk * nc;     % letters in reading order, row by row
        lStill = char('A' + first + col - 1); lDet = char('A' + first + nInBlk + col - 1);
        P = S.(G{g, 1}); [x, o, xl, dr, xlab] = centredX(P, opt.Fig1Zero);
        nNt = sum(P.n(:, o) > 0, 1);                            % nights with data in each hour
        mu = P.mean(o, 1)'; ok = isfinite(mu) & nNt >= opt.MinNights;    % mean only where enough nights
        % (A, B) still fraction: single nights grey, mean +- s.e.m. black
        ax = nexttile(T, tStill); hold(ax, 'on');
        for r = 1:size(P.perNight, 1)                          % first night after placement (row 1) dashed
            ls = '-'; if r == 1 && opt.MarkFirstNight, ls = '--'; end
            [xx, yy] = gapAt0(x, 100 * P.perNight(r, o, 1), opt.Fig1Zero);
            plot(ax, xx, yy, ls, 'Color', C.grey, 'LineWidth', 0.6);
        end
        se = P.sem(o, 1)'; se(~isfinite(se)) = 0;
        errorbar(ax, x(ok), 100 * mu(ok), 100 * se(ok), 'k-o', 'LineWidth', 1, ...
                 'MarkerFaceColor', 'k', 'MarkerSize', 3, 'CapSize', 0);
        fitY(ax); shadeBox(ax, dr(1), dr(2), 0, ax.YLim(2), C.shade); xlim(ax, xl); set(ax, 'XTick', -12:3:12, 'Layer', 'top');
        if col == 1, ylabel(ax, 'Still (% of animals)'); end
        title(ax, sprintf('%s (%d nights)', G{g, 2}, size(P.perNight, 1)), 'FontWeight', 'normal');
        panel(ax, lStill);
        % (C, D) detected animals per sample: single nights grey, pooled black
        ax = nexttile(T, tDet); hold(ax, 'on');
        dn = P.detected ./ P.nSamples; dn(P.nSamples == 0) = NaN; dn = dn(:, o);
        for r = 1:size(dn, 1)
            ls = '-'; if r == 1 && opt.MarkFirstNight, ls = '--'; end
            [xx, yy] = gapAt0(x, dn(r, :), opt.Fig1Zero);
            plot(ax, xx, yy, ls, 'Color', C.grey, 'LineWidth', 0.6);
        end
        nd = sum(isfinite(dn), 1); okd = nd >= opt.MinNights;  % mean +- s.e.m. over nights, as in A, B
        md = mean(dn, 1, 'omitnan'); sd = std(dn, 0, 1, 'omitnan') ./ sqrt(max(nd, 1)); sd(nd < 2) = 0;
        errorbar(ax, x(okd), md(okd), sd(okd), 'k-o', 'LineWidth', 1, 'MarkerFaceColor', 'k', 'MarkerSize', 3, 'CapSize', 0);
        yline(ax, G{g, 3}, ':', 'Color', C.grey);
        fitY(ax); shadeBox(ax, dr(1), dr(2), 0, ax.YLim(2), C.shade); xlim(ax, xl); set(ax, 'XTick', -12:3:12, 'Layer', 'top');
        xlabel(ax, xlab);
        if col == 1, ylabel(ax, 'Candidate spots per sample'); end
        panel(ax, lDet);
    end
end


%% ===== Figure 1, overlay: all groups on one axis =====
function f = fig1overlay(S, opt, C)
% one line per group = mean over nights (hours with at least MinNights nights);
% colour families by group size: 10 animals blue, 6 green, 5 orange-red
    G = {'P102', '10-A', 10, [0.62 0.79 0.88]; 'P105', '10-B', 10, [0.26 0.57 0.78]; ...
         'P104', '10-C', 10, [0.03 0.27 0.58]; 'P61', '6-A', 6, [0.17 0.60 0.17]; ...
         'P51', '5-A', 5, [0.99 0.68 0.42]; 'P52', '5-B', 5, [0.90 0.33 0.05]; 'P54', '5-C', 5, [0.55 0.14 0.00]};
    G = G(isfield(S, G(:, 1)'), :);
    if isempty(G), warning('paperFigures:fig1', 'Fig. 1 needs nightProfile outputs.'); f = []; return; end
    nG = size(G, 1);
    f = newFig(18.3, 7, opt);
    T = tiledlayout(f, 1, 3, 'TileSpacing', 'compact', 'Padding', 'loose');
    ax = gobjects(1, 3);
    for k = 1:3, ax(k) = nexttile(T, k); hold(ax(k), 'on'); end
    h = gobjects(1, nG); lab = cell(1, nG); darkH = 12; xl = [-12 12]; dr = [0 12]; xlab = '';
    for g = 1:nG
        P = S.(G{g, 1}); col = G{g, 4}; darkH = P.darkHours;
        x0 = P.mid(:)'; [x, o, xl, dr, xlab] = centredX(P, opt.Fig1Zero);
        nNt = sum(P.n > 0, 1);
        y = 100 * P.mean(:, 1)'; y(~(isfinite(y) & nNt >= opt.MinNights)) = NaN;
        y0 = mean(y(P.dark(:)' & x0 < 3), 'omitnan');                % the group's first 3 h of darkness
        y = y(o);
        st = {'-o', 'Color', col, 'MarkerFaceColor', col, 'MarkerSize', 2.5, 'LineWidth', 1};
        h(g) = plot(ax(1), x, y, st{:});
        plot(ax(2), x, y - y0, st{:});
        dn = P.detected ./ P.nSamples; dn(P.nSamples == 0) = NaN;
        md = mean(dn, 1, 'omitnan'); md(sum(isfinite(dn), 1) < opt.MinNights) = NaN;
        plot(ax(3), x, md(o) / G{g, 3}, st{:});
        lab{g} = sprintf('%s (%d nights)', G{g, 2}, size(P.perNight, 1));
    end
    yline(ax(2), 0, ':', 'Color', C.grey); yline(ax(3), 1, ':', 'Color', C.grey);
    fitY(ax(1)); fitY(ax(3));
    ylim(ax(2), 'auto'); yl = ylim(ax(2)); ylim(ax(2), yl);
    ylab = {'Still (% of animals)', 'Change in still from first 3 h (% points)', 'Candidate spots per sample / group size'};
    for k = 1:3
        yl = ylim(ax(k));
        shadeBox(ax(k), dr(1), dr(2), yl(1), yl(2), C.shade);
        xlim(ax(k), xl); set(ax(k), 'XTick', -12:3:12, 'Layer', 'top');
        xlabel(ax(k), xlab); ylabel(ax(k), ylab{k});
        panel(ax(k), char('A' + k - 1));
    end
    lg = legend(ax(1), h, lab, 'Box', 'off'); lg.Layout.Tile = 'east';
end


%% ===== Figure 2: manual scoring, 3-animal group =====
function f = fig2(S, opt, C)
    if ~isfield(S, 'Q3') || ~isfield(S.Q3, 'byHour')
        warning('paperFigures:fig2', 'Fig. 2 needs S.Q3 from scoreEvents(..., ''Mode'', ''analyze'', ''LightsOff'', ...).');
        f = []; return
    end
    B = S.Q3.byHour; ed = B.edges; x = (ed(1:end - 1) + ed(2:end)) / 2;
    f = newFig(8, 6.5, opt);
    ax = axes(f); hold(ax, 'on');
    nF = size(B.quiet, 1); cols = [C.grey; 0 0 0; C.dark; C.light];
    names = opt.Fig2Names; if numel(names) < nF, names = [names, arrayfun(@(k) sprintf('Night %d', k), numel(names) + 1:nF, 'UniformOutput', false)]; end
    h = gobjects(1, nF);
    for k = 1:nF
        n = B.n(k, :); q = 100 * B.quiet(k, :) ./ max(n, 1); q(n == 0) = NaN;
        se = 100 * sqrt((q / 100) .* (1 - q / 100) ./ max(n, 1));              % binomial s.e. of the share
        h(k) = errorbar(ax, x, q, se, '-o', 'Color', cols(min(k, 4), :), 'MarkerFaceColor', cols(min(k, 4), :), ...
                    'MarkerSize', 3.5, 'LineWidth', 1, 'CapSize', 2);
        for b = find(n > 0)
            text(ax, x(b) + 0.25, q(b) + se(b) + 1.5, sprintf('%d', n(b)), 'HorizontalAlignment', 'center', ...
                 'VerticalAlignment', 'bottom', 'Color', cols(min(k, 4), :), 'FontSize', opt.FontSize - 1);
        end
    end
    lab = arrayfun(@(b) sprintf('%g-%g', ed(b), ed(b + 1)), 1:numel(x), 'UniformOutput', false);
    set(ax, 'XTick', x, 'XTickLabel', lab, 'XLim', [ed(1) ed(end)]);
    ylim(ax, [0 max(50, 10 * ceil(max(100 * B.quiet ./ max(B.n, 1), [], 'all') * 1.2 / 10))]);
    xlabel(ax, 'Hours after lights-off'); ylabel(ax, 'Quiet (% of scored animals)');
    legend(ax, h, names(1:nF), 'Box', 'off', 'Location', 'northwest');
    title(ax, 'Group 3-A, blind manual scoring (dark clips)', 'FontWeight', 'normal');
end


%% ===== Figure 3: individual movement in light and dark (6-animal group) =====
function f = fig3(S, opt, C)
    f = newFig(18, 12, opt);
    T = tiledlayout(f, 2, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
    A = S.A1; b = A.blocks(1); pxmm = A.pxPerMm; lab = b.labels; nA = numel(lab);

    % (A) paths over 2 min, light and dark, on the jar outline
    if isfield(S, 'W1'), cen = S.W1.arena(1:2); R = S.W1.arena(3); else, cen = [nanmed(b.X(:)) nanmed(b.Y(:))]; R = NaN; end
    tOff = firstSwitch(A, 0);
    win = {tOff - 3600, 'light, 1 h before lights-off'; tOff + 5400, 'dark, 1.5 h after lights-off'};
    for w = 1:2
        ax = nexttile(T, w); hold(ax, 'on'); axis(ax, 'equal', 'off');
        m = b.t >= win{w, 1} & b.t < win{w, 1} + 120;
        if isfinite(R), circ(ax, 0, 0, R / pxmm, C.grey); end
        for a = 1:nA
            plot(ax, (b.X(m, a) - cen(1)) / pxmm, (b.Y(m, a) - cen(2)) / pxmm, '-', 'Color', C.animals(a, :), 'LineWidth', 0.6);
        end
        set(ax, 'YDir', 'reverse');
        xlim(ax, [-45 45]); ylim(ax, [-45 45]);      % same scale in both panels (container radius ~40 mm)
        title(ax, win{w, 2}, 'FontWeight', 'normal');
        if w == 1, panel(ax, 'A'); plot(ax, [-35 -25], [44 44], 'k-', 'LineWidth', 1); text(ax, -30, 48, '10 mm', 'HorizontalAlignment', 'center'); end
    end

    % (B) speed distribution in light and dark, with the rest threshold
    ax = nexttile(T, 3); hold(ax, 'on');
    spd = b.spd / pxmm; ed = logspace(-1.3, 1.6, 45); ctr = sqrt(ed(1:end - 1) .* ed(2:end));
    for ph = [1 0]
        v = spd(repmat(b.ph(:) == ph, 1, nA) & isfinite(spd));
        n = histcounts(v, ed, 'Normalization', 'probability');
        plot(ax, ctr, n, '-', 'Color', phCol(ph, C), 'LineWidth', 1);
    end
    xline(ax, A.restSpeedPx / pxmm, '--', 'Color', C.grey);
    set(ax, 'XScale', 'log'); xlabel(ax, 'Speed (mm s^{-1})'); ylabel(ax, 'Proportion of samples');
    legend(ax, {'Light', 'Dark', 'Rest threshold'}, 'Box', 'off', 'Location', 'northwest');
    panel(ax, 'B');

    % (C) rest per animal, dark vs light, both sessions
    ax = nexttile(T, 4); hold(ax, 'on');
    sets = {S.A1, '23 Jul', 'o'};
    if isfield(S, 'A2e'), sets(end + 1, :) = {S.A2e, '24 Jul', 's'}; end
    for s = 1:size(sets, 1)
        D = [paVal(sets{s, 1}, 'restPercent', 'light', lab), paVal(sets{s, 1}, 'restPercent', 'dark', lab)];
        pairLines(ax, D, C, sets{s, 3});
    end
    set(ax, 'XTick', [1 2], 'XTickLabel', {'Light', 'Dark'}, 'XLim', [0.6 2.4]);
    ylabel(ax, 'Rest (% of time)'); title(ax, 'Circles 23 Jul, squares 24 Jul', 'FontWeight', 'normal');
    panel(ax, 'C');

    % (D) mean speed of the group in 5-min bins over session 1
    ax = nexttile(T, 5, [1 2]); hold(ax, 'on');
    t0 = startHour(A); bin = floor(b.t(:) / 300); ub = unique(bin(isfinite(bin)));
    ms = nan(numel(ub), 1); se = ms; dk = false(numel(ub), 1);
    for i = 1:numel(ub)
        w = bin == ub(i); pa = mean(spd(w, :), 1, 'omitnan');          % per-animal mean speed in the bin
        ms(i) = mean(pa, 'omitnan'); se(i) = semCols(pa(:)); dk(i) = mean(b.ph(w)) < 0.5;
    end
    hb = t0 + (ub + 0.5) * 300 / 3600;
    gap = [false; diff(ub) > 1]; ms(gap) = NaN;                     % no lines across tracking gaps
    shadeSem(ax, hb, ms, se, [0.3 0.3 0.3]);
    plot(ax, hb, ms, 'k-', 'LineWidth', 0.8);
    yl = [0 max(ms + se) * 1.1]; ylim(ax, yl);
    shadeRuns(ax, hb, dk, 300 / 3600, C.shade, yl);
    xlabel(ax, 'Time of day (23-24 July)'); ylabel(ax, 'Mean speed (mm s^{-1})');
    xlim(ax, [floor(min(hb)) ceil(max(hb))]);
    tk = ceil(min(hb) / 4) * 4 : 4 : max(hb);                        % ticks every 4 h, as clock times
    set(ax, 'XTick', tk, 'XTickLabel', compose('%02d:00', mod(tk, 24)));
    panel(ax, 'D');

    % (E, F) session 2 by time of night: rest and median bout per animal
    if all(isfield(S, {'A2e', 'A2m'}))
        per = {S.A2e, 'light'; S.A2e, 'dark'; S.A2m, 'dark'; S.A2m, 'light'};
        names = {'Evening', 'Early dark', 'Late dark', 'Morning'};
        meas = {'restPercent', 'Rest (% of time)', 'E'; 'medianBoutS', 'Median rest bout (s)', 'F'};
        for q = 1:2
            ax = nexttile(T, 6 + q, [1 1]); hold(ax, 'on');
            V = nan(nA, 4);
            for j = 1:4, V(:, j) = paVal(per{j, 1}, meas{q, 1}, per{j, 2}, lab); end
            shadeBox(ax, 1.5, 3.5, 0, 1e3, C.shade);
            for a = 1:nA, plot(ax, 1:4, V(a, :), '-', 'Color', [C.grey 0.6], 'LineWidth', 0.6); end
            errorbar(ax, 1:4, mean(V, 1, 'omitnan'), semCols(V), 'k-o', 'LineWidth', 1.2, 'MarkerFaceColor', 'k', ...
                     'MarkerSize', 3, 'CapSize', 3);
            ylim(ax, [0 max(V(:)) * 1.1]);
            set(ax, 'XTick', 1:4, 'XTickLabel', names, 'XLim', [0.6 4.4]); xtickangle(ax, 30);
            ylabel(ax, meas{q, 2}); panel(ax, meas{q, 3});
            if q == 1, title(ax, 'Second session, by time of night', 'FontWeight', 'normal'); end
        end
    end
end


%% ===== Figure 4: wall following (6-animal group) =====
function f = fig4(S, opt, C)
    f = newFig(18, 10, opt);
    T = tiledlayout(f, 2, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
    Ws = {}; if isfield(S, 'W1'), Ws{end + 1} = S.W1; end; if isfield(S, 'W2e'), Ws{end + 1} = S.W2e; end

    % (A, B) where the animals were, light and dark (log density, jar radii)
    ed = linspace(-1.1, 1.1, 89); ctr = (ed(1:end - 1) + ed(2:end)) / 2;
    [cx, cy] = meshgrid(ctr, ctr); outside = hypot(cx, cy) > 1.05;
    tl = {1, 'Light', 'A'; 0, 'Dark', ''};   % paper: one panel A (light | dark)
    for q = 1:2
        H = zeros(numel(ctr));
        for k = 1:numel(Ws)
            s = Ws{k}.sample; m = repmat(s.ph(:) == tl{q, 1}, 1, size(s.xn, 2)) & isfinite(s.xn);
            h = histcounts2(double(s.yn(m)), double(s.xn(m)), ed, ed);
            H = H + h / max(1, sum(h(:))) / numel(Ws);
        end
        L = log10(H + 1e-6); L(outside) = NaN;
        ax = nexttile(T, q); imagesc(ax, ctr, ctr, L, 'AlphaData', ~isnan(L)); axis(ax, 'image', 'off'); hold(ax, 'on');
        circ(ax, 0, 0, 1, 'k'); colormap(ax, whiteOrangeBlack(256)); clim(ax, [-5 -1.5]);
        title(ax, tl{q, 2}, 'FontWeight', 'normal'); panel(ax, tl{q, 3});
        if q == 2, cb = colorbar(ax); cb.Label.String = 'log_{10} share of time'; end
    end

    % (C) distance from the wall, resting and moving, light and dark
    ax = nexttile(T, 3, [1 2]); hold(ax, 'on');
    ed = 0:1:40; ctr = ed(1:end - 1) + 0.5; sty = {'-', ':'};
    for ph = [1 0]
        for st = 1:2
            v = [];
            for k = 1:numel(Ws)
                s = Ws{k}.sample; sel = ternary(st == 1, s.resting, s.moving);
                m = repmat(s.ph(:) == ph, 1, size(s.dWall, 2)) & sel & isfinite(s.dWall);
                v = [v; s.dWall(m)]; %#ok<AGROW>
            end
            plot(ax, ctr, histcounts(v, ed, 'Normalization', 'probability'), sty{st}, 'Color', phCol(ph, C), 'LineWidth', 1);
        end
    end
    set(ax, 'YScale', 'log'); xlabel(ax, 'Distance from the wall (mm)'); ylabel(ax, 'Proportion of samples');
    legend(ax, {'Light, resting', 'Light, moving', 'Dark, resting', 'Dark, moving'}, 'Box', 'off');
    panel(ax, 'B');

    % (D, E) centre crossings and direction reversals per animal and session
    meas = {'centreCrossingsPerHour', 'Centre crossings (h^{-1})', 'D'; 'reversalsPerHour', 'Direction reversals (h^{-1})', 'E'};
    for q = 1:2
        ax = nexttile(T, 6 + q); hold(ax, 'on');
        mk = 'os';
        for k = 1:numel(Ws)
            lab = Ws{k}.labels;
            D = [waVal(Ws{k}, meas{q, 1}, 'light', lab), waVal(Ws{k}, meas{q, 1}, 'dark', lab)];
            pairLines(ax, D, C, mk(k));
        end
        set(ax, 'XTick', [1 2], 'XTickLabel', {'Light', 'Dark'}, 'XLim', [0.6 2.4]);
        ylabel(ax, meas{q, 2}); panel(ax, meas{q, 3});
    end
    % (F) near-wall share in all eight groups (identity-free; wallShare summary sheet)
    ax = nexttile(T, 5, [1 2]); hold(ax, 'on');
    if isfield(S, 'WS')
        W = S.WS; G8 = {'10-A', '10-B', '10-C', '6-A', '5-A', '5-B', '5-C', '3-A'}; G8 = G8(ismember(G8, W.group));
        ph2 = {'light', 'dark'}; dx = [-0.18 0.18]; cols = {C.light, [0.1 0.1 0.1]}; hb = gobjects(1, 2);
        for g = 1:numel(G8)
            for q = 1:2
                r = strcmp(W.group, G8{g}) & strcmp(W.phase, ph2{q});
                if ~any(r), continue; end
                x = g + dx(q);
                plot(ax, [x x], [W.minSessionPct(r) W.maxSessionPct(r)], '-', 'Color', cols{q}, 'LineWidth', 0.8);
                hb(q) = plot(ax, x, W.nearWallPct(r), 'o', 'MarkerFaceColor', cols{q}, 'MarkerEdgeColor', cols{q}, 'MarkerSize', 4);
            end
            c = mean(W.chancePct(strcmp(W.group, G8{g})));
            plot(ax, g + [-0.35 0.35], [c c], ':', 'Color', C.grey, 'LineWidth', 1);
        end
        set(ax, 'XTick', 1:numel(G8), 'XTickLabel', G8, 'XLim', [0.4 numel(G8) + 0.6]); ylim(ax, [0 100]);
        ylabel(ax, 'Within 5 mm of the wall (%)');
        legend(ax, [hb(1:2) plot(ax, NaN, NaN, ':', 'Color', C.grey)], {'Light', 'Dark', 'Uniform use (chance)'}, ...
               'Box', 'off', 'Location', 'southwest', 'Orientation', 'horizontal');
        panel(ax, 'C');
    else
        axis(ax, 'off');
    end
end

function m = whiteOrangeBlack(n)
% sequential colour map: white -> orange -> black (log share of time, A and B)
    k = [1 1 1; 0.98 0.75 0.40; 0.93 0.50 0.05; 0.45 0.18 0.02; 0 0 0];
    m = interp1(linspace(0, 1, size(k, 1)), k, linspace(0, 1, n));
end


%% ===== Figure 5: hourly identity-free rest, 5-animal group 2 vs 6-animal group =====
function f = fig5(S, opt, C)
    f = newFig(12, 7, opt);
    ax = axes(f); hold(ax, 'on');
    dur = mod(opt.LightsOn - opt.LightsOff, 24);
    shadeBox(ax, 0, dur, 0, 100, C.shade);
    leg = {}; h = [];
    if isfield(S, 'R52d')
        B = S.R52d.bins; tn = toDatenum(B.start);
        hod = mod(tn, 1) * 24 + 0.5;                                % bin centre, clock hours
        x = sinceLightsOff(hod, opt);
        [x, o] = sort(x); y = B.restPct(o);
        h(end + 1) = plot(ax, x, y, '-o', 'Color', [0.1 0.5 0.3], 'MarkerFaceColor', [0.1 0.5 0.3], 'MarkerSize', 3, 'LineWidth', 1);
        leg{end + 1} = 'Group 5-B (19-20 Jul)';
    end
    % one series per session: its parts (proofread tracks, identity-free night files, evening /
    % morning parts) are pooled by clock hour, so an hour split between two parts is one point
    s2 = {'A2e', 'A2m'}; if isfield(S, 'A2'), s2 = {'A2'}; end          % A2: display only, with the excluded hour
    sets = {{'A1', 'A1n'}, 'Group 6-A, 23-24 Jul', 'o', [0.55 0.1 0.1]; ...
            s2, 'Group 6-A, 24-25 Jul', 's', [0.45 0.3 0.7]; ...
            {'A10'}, 'Group 10-C, 31 Jul-1 Aug', '^', [0.15 0.4 0.65]};
    if isfield(S, 'A2') && ~isempty(opt.ExcludedWindow)
        xw = sinceLightsOff(opt.ExcludedWindow, opt);
        hw = shadeBox(ax, xw(1), xw(2), 0, 100, [0.78 0.78 0.82]);
        uistack(hw, 'up', 1);                                          % above the dark shading, below the data
        text(ax, mean(xw), 80, {'experimenter', 'in room'}, 'HorizontalAlignment', 'center', ...
             'VerticalAlignment', 'middle', 'FontSize', opt.FontSize - 1, 'Color', [0.3 0.3 0.3]);
    end
    for s = 1:size(sets, 1)
        parts = sets{s, 1}(isfield(S, sets{s, 1}));
        if isempty(parts), continue; end
        [x, y, se, hr] = hourlyFreeRestPooled(cellfun(@(n) S.(n), parts, 'UniformOutput', false), opt);
        col = sets{s, 4};
        if s == 2 && isfield(S, 'A2') && ~isempty(opt.ExcludedWindow)   % mark hours containing the excluded window
            hc = mod(hr, 24); w = opt.ExcludedWindow;
            mk = isfinite(y(:)) & hc(:) < w(2) & hc(:) + 1 > w(1);
            text(ax, x(mk), y(mk) + 3, '*', 'HorizontalAlignment', 'center', 'Color', col, 'FontSize', opt.FontSize + 2);
        end
        if opt.HourlyBands
            shadeSem(ax, x, y, se, col);
            ok = isfinite(y(:)); iso = ok & ~[false; ok(1:end - 1)] & ~[ok(2:end); false];   % points without neighbours: no band, so a bar
            if any(iso), errorbar(ax, x(iso), y(iso), se(iso), 'LineStyle', 'none', 'Color', col, 'CapSize', 2, 'HandleVisibility', 'off'); end
        end
        hh = plot(ax, x, y, ['-' sets{s, 3}], 'Color', col, 'MarkerFaceColor', 'w', 'MarkerSize', 3, 'LineWidth', 1);
        h(end + 1) = hh; leg{end + 1} = sets{s, 2}; %#ok<AGROW>
    end
    xlim(ax, [-9 16]); ylim(ax, [0 100]);
    xlabel(ax, 'Hours since lights-off'); ylabel(ax, 'Rest, identity-free (% of animals)');
    legend(ax, h, leg, 'Box', 'off', 'Location', 'southwest');
    text(ax, dur / 2, 2, 'Dark', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom');
end


%% ===== Figure 6: neighbours interrupt rest =====
function f = fig6(S, opt, C)
    f = newFig(18, 11, opt);
    T = tiledlayout(f, 2, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
    I = S.I61; Ts = I.summary;

    % (A) woken beyond baseline by prior rest duration
    ax = nexttile(T, 1); hold(ax, 'on');
    bins = {'3-10', '10-30', '30-120'};
    V = nan(3, 2); E = V;
    for j = 1:3
        V(j, 1) = sumVal(Ts, sprintf('dark, rested %s s', bins{j}), 'pAttributable');
        V(j, 2) = sumVal(Ts, sprintf('light, rested %s s', bins{j}), 'pAttributable');
        E(j, :) = [paSE(Ts, sprintf('dark, rested %s s', bins{j})), paSE(Ts, sprintf('light, rested %s s', bins{j}))];
    end
    phBars(ax, V, C, E); set(ax, 'XTick', 1:3, 'XTickLabel', strcat(bins, ' s'));
    xlabel(ax, 'Rested before the pass'); ylabel(ax, 'Woken beyond baseline'); ylim(ax, [0 1]);
    legend(ax, {'Dark', 'Light'}, 'Box', 'off'); panel(ax, 'A');

    % (B) by closest distance of the pass
    ax = nexttile(T, 2); hold(ax, 'on');
    rd = Ts.subset(startsWith(Ts.subset, 'dark, closest'));
    V = nan(numel(rd), 2); E = V; xl = cell(1, numel(rd));
    for j = 1:numel(rd)
        V(j, 1) = sumVal(Ts, rd{j}, 'pAttributable');
        V(j, 2) = sumVal(Ts, strrep(rd{j}, 'dark', 'light'), 'pAttributable');
        E(j, :) = [paSE(Ts, rd{j}), paSE(Ts, strrep(rd{j}, 'dark', 'light'))];
        xl{j} = regexprep(strtrim(strrep(rd{j}, 'dark, closest', '')), '\.0(?=\D|$)', '');   % '0.0-2.0 mm' -> '0-2 mm'
        xl{j} = strtrim(strrep(xl{j}, 'mm', ''));
    end
    phBars(ax, V, C, E); set(ax, 'XTick', 1:numel(rd), 'XTickLabel', xl);
    xlabel(ax, 'Closest distance of the pass (mm)'); ylim(ax, [0 1]); panel(ax, 'B');

    % (C) dark vs light per animal
    ax = nexttile(T, 3); hold(ax, 'on');
    P = I.perFocal; labs = unique(P.focal, 'stable'); D = nan(numel(labs), 2);
    for a = 1:numel(labs)
        D(a, 1) = valOf(P, strcmp(P.focal, labs{a}) & strcmp(P.phase, 'light'), 'pAttributable');
        D(a, 2) = valOf(P, strcmp(P.focal, labs{a}) & strcmp(P.phase, 'dark'), 'pAttributable');
    end
    pairLines(ax, D, C, 'o');
    set(ax, 'XTick', [1 2], 'XTickLabel', {'Light', 'Dark'}, 'XLim', [0.6 2.4]); ylim(ax, [0 1]);
    ylabel(ax, 'Woken beyond baseline'); panel(ax, 'C');

    % (D) starts of swimming followed by a resting neighbour within 3 s
    ax = nexttile(T, 6); hold(ax, 'on');
    Fo = I.follow; w = Fo.leaderStarts; wn = Fo.startsNear;
    obs = [sum(Fo.follows) / sum(w), sum(Fo.followsNear) / sum(wn)];
    nul = [sum(Fo.pFollowNull .* w, 'omitnan') / sum(w), sum(Fo.pFollowNearNull .* wn, 'omitnan') / sum(wn)];
    b = bar(ax, 1:2, [obs; nul]', 0.8, 'EdgeColor', 'none');
    b(1).FaceColor = [0.2 0.2 0.2]; b(2).FaceColor = C.null;
    nObs = [sum(w), sum(wn)];
    barErr(ax, b, [sqrt(obs .* (1 - obs) ./ nObs); zeros(1, 2)]');   % binomial s.e. of the observed share
    set(ax, 'XTick', 1:2, 'XTickLabel', {'All pairs', 'Within 10 mm'});
    ylabel(ax, 'P(neighbour starts within 3 s)'); ylim(ax, [0 max([obs nul]) * 1.35]);
    legend(ax, {'Observed', 'Shifted timelines'}, 'Box', 'off', 'Location', 'north');
    panel(ax, 'F');

    % (E) coupling of activity, near and far
    if isfield(S, 'L61')
        ax = nexttile(T, 7); hold(ax, 'on');
        Cp = S.L61.coupling; ph = {'dark', 'light'}; V = nan(4, 2); xl = {};
        for q = 1:2
            r = strcmp(Cp.phase, ph{q});
            V(2 * q - 1, :) = [valOf(Cp, r, 'pOtherMoving_focalMoving_near'), valOf(Cp, r, 'null_near')];
            V(2 * q, :) = [valOf(Cp, r, 'pOtherMoving_focalMoving_far'), valOf(Cp, r, 'null_far')];
            xl = [xl, {sprintf('%s <10 mm', ph{q}), sprintf('%s >30 mm', ph{q})}]; %#ok<AGROW>
        end
        b = bar(ax, V, 0.8, 'EdgeColor', 'none'); b(1).FaceColor = [0.2 0.2 0.2]; b(2).FaceColor = C.null;
        set(ax, 'XTick', 1:4, 'XTickLabel', xl); xtickangle(ax, 30); ylim(ax, [0 1]);
        ylabel(ax, 'P(other moving | focal moving)'); panel(ax, 'G');
    end

    % (F, G) across groups: passes per animal and hour; woken beyond baseline
    G = {'I52f', '5-B'; 'I61f', '6-A'; 'I104f', '10-C'};
    have = isfield(S, G(:, 1)');
    if any(have)
        rate = nan(3, 1); rse = rate; pa = nan(3, 2); pse = pa;
        for g = find(have)
            Tg = S.(G{g, 1}).summary; nPass = sumVal(Tg, 'all', 'approaches');
            rate(g) = nPass / prod(opt.PassHours(g, :));
            rse(g) = sqrt(nPass) / prod(opt.PassHours(g, :));                 % Poisson s.e. of the count
            pa(g, :) = [sumVal(Tg, 'dark', 'pAttributable'), sumVal(Tg, 'light', 'pAttributable')];
            pse(g, :) = [paSE(Tg, 'dark'), paSE(Tg, 'light')];
        end
        ax = nexttile(T, 4); hold(ax, 'on');
        ok = isfinite(rate) & rate > 0;
        lo = 10 ^ floor(log10(min(rate(ok)) / 2)); hi = 10 ^ ceil(log10(max(rate(ok)) * 1.5));
        bF = bar(ax, rate, 0.6, 'FaceColor', [0.3 0.3 0.3], 'EdgeColor', 'none', 'BaseValue', lo);
        barErr(ax, bF, rse);
        for g = find(ok)'
            text(ax, g, (rate(g) + rse(g)) * 1.12, sprintf('%.1f', rate(g)), 'HorizontalAlignment', 'center', ...
                 'VerticalAlignment', 'bottom', 'FontSize', opt.FontSize - 1);
        end
        set(ax, 'XTick', 1:3, 'XTickLabel', G(:, 2), 'YScale', 'log', 'YLim', [lo hi], 'XLim', [0.4 3.6]);
        yt = [0.1 0.3 1 3 10 30 100]; set(ax, 'YTick', yt(yt >= lo & yt <= hi)); xtickangle(ax, 30);
        ylabel(ax, 'Close passes per animal and hour'); panel(ax, 'D');
        ax = nexttile(T, 5); hold(ax, 'on'); phBars(ax, pa, C, pse);
        set(ax, 'XTick', 1:3, 'XTickLabel', G(:, 2)); xtickangle(ax, 30); ylim(ax, [0 0.6]);
        ylabel(ax, 'Woken beyond baseline (identity-free)'); panel(ax, 'E');
    end

    % (H) rest-bout ends per hour at rest, light vs dark, with and without neighbour-caused ends
    if isfield(S, 'H61')
        ax = nexttile(T, 8); hold(ax, 'on');
        P = S.H61.perAnimal; labs = unique(P.animal, 'stable'); phs = {'light', 'dark'};
        E = {nan(numel(labs), 2), nan(numel(labs), 2)};
        flds = {'boutEndsPerRestH', 'endsPerRestH_spontaneous'};   % all ends; without neighbour-caused ends
        for a = 1:numel(labs)
            for q = 1:2
                r = strcmp(P.animal, labs{a}) & strcmp(P.phase, phs{q});
                for k = 1:2, E{k}(a, q) = valOf(P, r, flds{k}); end
            end
        end
        xs = {[1 2], [3.3 4.3]}; mk = {'o', 's'};
        for k = 1:2
            for a = 1:numel(labs)
                plot(ax, xs{k}, E{k}(a, :), ['-' mk{k}], 'Color', C.grey, 'MarkerSize', 3, 'MarkerFaceColor', 'w', 'LineWidth', 0.6);
            end
            errorbar(ax, xs{k}, mean(E{k}, 1, 'omitnan'), semCols(E{k}), ['-' mk{k}], 'Color', 'k', ...
                     'MarkerFaceColor', 'k', 'MarkerSize', 4, 'LineWidth', 1.2, 'CapSize', 3);
        end
        set(ax, 'XTick', [1 2 3.3 4.3], 'XTickLabel', {'Light', 'Dark', 'Light', 'Dark'}, 'XLim', [0.5 4.8]);
        yl = ylim(ax); ylim(ax, [0 yl(2) * 1.15]);
        text(ax, 1.5, yl(2) * 1.08, 'All ends', 'HorizontalAlignment', 'center');
        text(ax, 3.8, yl(2) * 1.08, 'No neighbour', 'HorizontalAlignment', 'center');
        ylabel(ax, 'Rest-bout ends per hour at rest'); panel(ax, 'H');
    end
end


%% ===== helpers =====
function f = newFig(wCm, hCm, opt)
    f = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 wCm hCm]);
    set(f, 'DefaultAxesFontSize', opt.FontSize, 'DefaultTextFontSize', opt.FontSize, ...
        'DefaultAxesFontName', 'Arial', 'DefaultTextFontName', 'Arial', 'DefaultAxesTickDir', 'out', ...
        'DefaultAxesBox', 'off', 'DefaultAxesLineWidth', 0.5, 'DefaultLegendFontSize', opt.FontSize - 1);
end

function panel(ax, s)
    text(ax, -0.18, 1.08, s, 'Units', 'normalized', 'FontWeight', 'bold', 'FontSize', 9);
end

function c = phCol(ph, C)
    if ph == 0, c = C.dark; else, c = C.light; end
end

function circ(ax, x0, y0, r, col)
    a = linspace(0, 2 * pi, 200); plot(ax, x0 + r * cos(a), y0 + r * sin(a), '-', 'Color', col, 'LineWidth', 0.5);
end

function pairLines(ax, D, C, mk)
% one grey line per animal from column 1 (light) to column 2 (dark), mean in black
    for a = 1:size(D, 1)
        plot(ax, [1 2], D(a, :), ['-' mk], 'Color', C.grey, 'MarkerSize', 3, 'MarkerFaceColor', 'w', 'LineWidth', 0.6);
    end
    errorbar(ax, [1 2], mean(D, 1, 'omitnan'), semCols(D), ['-' mk], 'Color', 'k', 'MarkerFaceColor', 'k', ...
             'MarkerSize', 4, 'LineWidth', 1.2, 'CapSize', 3);   % mean +- s.e.m. across animals
end

function s = semCols(D)
% s.e.m. of each column across rows (animals), NaN-aware
    n = sum(isfinite(D), 1); s = std(D, 0, 1, 'omitnan') ./ sqrt(max(n, 1)); s(n < 2) = 0;
end

function se = paSE(T, subset)
% standard error of 'woken beyond baseline' from the binomial s.e. of the waking share:
% pAttributable = (pWake - pBase) / (1 - pBase)  ->  se = sqrt(pWake (1 - pWake) / n) / (1 - pBase)
    n = sumVal(T, subset, 'approaches'); pw = sumVal(T, subset, 'pWake'); pb = sumVal(T, subset, 'pBaseline');
    se = sqrt(pw .* (1 - pw) ./ max(n, 1)) ./ max(1 - pb, eps);
    if ~(n > 0), se = NaN; end
end

function barErr(ax, b, E)
% error bars on the centres of (grouped) bars; E has the size of the bars' data
    for k = 1:numel(b)
        x = b(k).XEndPoints; y = b(k).YEndPoints;
        errorbar(ax, x, y, E(:, k)', 'k', 'LineStyle', 'none', 'CapSize', 2, 'LineWidth', 0.7, 'HandleVisibility', 'off');
    end
end

function shadeSem(ax, x, m, s, col)
% mean line with a +- s.e.m. band; breaks at NaN
    x = x(:); m = m(:); s = s(:); s(~isfinite(s)) = 0;
    ok = isfinite(m); r = bwRuns(ok);
    for k = 1:size(r, 1)
        i = r(k, 1):r(k, 2);
        if numel(i) > 1
            fill(ax, [x(i); flipud(x(i))], [m(i) - s(i); flipud(m(i) + s(i))], col, 'FaceAlpha', 0.25, ...
                 'EdgeColor', 'none', 'HandleVisibility', 'off');
        end
    end
end

function r = bwRuns(ok)
% [start end] of runs of true
    ok = ok(:)'; d = diff([0 ok 0]); r = [find(d == 1); find(d == -1) - 1]';
end

function b = phBars(ax, V, C, E)
% V: rows = categories, columns = dark, light; E (optional): errors of the same size
    b = bar(ax, V, 0.8, 'EdgeColor', 'none');
    b(1).FaceColor = C.dark; if numel(b) > 1, b(2).FaceColor = C.light; end
    if nargin > 3 && ~isempty(E), barErr(ax, b, E); end
end

function v = paVal(A, field, ph, labs)
% per-animal value from sleapIndividuals' perAnimal table, in the order of labs
    T = A.perAnimal; v = nan(numel(labs), 1);
    if strcmp(field, 'meanSpeed')
        if any(strcmp(T.Properties.VariableNames, 'meanSpeedMmS')), field = 'meanSpeedMmS'; else, field = 'meanSpeedPxS'; end
    end
    for i = 1:numel(labs)
        r = find(strcmp(T.animal, labs{i}) & strcmp(T.phase, ph), 1);
        if ~isempty(r), v(i) = T.(field)(r); end
    end
end

function v = waVal(W, field, ph, labs)
    T = W.perAnimal; v = nan(numel(labs), 1);
    for i = 1:numel(labs)
        r = find(strcmp(T.animal, labs{i}) & strcmp(T.phase, ph), 1);
        if ~isempty(r), v(i) = T.(field)(r); end
    end
end

function v = sumVal(T, subset, field)
    r = find(strcmp(T.subset, subset), 1);
    if isempty(r), v = NaN; else, v = T.(field)(r); end
end

function v = valOf(T, r, field)
    r = find(r, 1);
    if isempty(r), v = NaN; else, v = T.(field)(r); end
end

function t = firstSwitch(A, newPhase)
% time (s from the session start) of the first switch into newPhase (0 = lights-off)
    sw = A.switchTimes; r = find(sw(:, 2) == newPhase, 1);
    if isempty(r), t = A.blocks(1).t(1) + 3600; else, t = sw(r, 1); end
end

function h = startHour(A)
% clock hour of the session start
    t0 = toDatenum(A.options.StartTime);
    h = mod(t0, 1) * 24;
end

function t = toDatenum(v)
% date number from a datenum, a datetime, or text in the usual formats
    if isnumeric(v), t = v; return; end
    if isa(v, 'datetime'), t = datenum(v); return; end
    if iscell(v) || (isstring(v) && numel(v) > 1)
        t = cellfun(@toDatenum, cellstr(v)); return
    end
    v = char(v);
    for f = {'yyyy-mm-dd HH:MM:SS', 'yyyy-mm-dd HH:MM', 'dd-mmm-yyyy HH:MM:SS', 'dd-mmm HH:MM', 'dd.mm.yyyy HH:MM'}
        try, t = datenum(v, f{1}); return; catch, end
    end
    t = datenum(v);
end

function x = sinceLightsOff(hod, opt)
% clock hours -> hours since lights-off; afternoon and evening before lights-off negative
    x = mod(hod - opt.LightsOff, 24);
    x(x > 15.5) = x(x > 15.5) - 24;
end

function h = shadeBox(ax, x0, x1, y0, y1, col)
% shaded background box, drawn as a 2 x 2-pixel image of one colour stretched over
% [x0 x1] x [y0 y1]: patches and rectangles are drawn as two triangles, which can
% show a white diagonal seam; an image cannot. Low-level call: axes direction and
% limits are not changed.
    yl = ylim(ax); ym = ylim(ax, 'mode');
    cd = repmat(reshape(col, 1, 1, 3), 2, 2);
    h = image('Parent', ax, 'XData', [x0 + (x1 - x0) / 4, x1 - (x1 - x0) / 4], ...
              'YData', [y0 + (y1 - y0) / 4, y1 - (y1 - y0) / 4], 'CData', cd, 'HandleVisibility', 'off');
    uistack(h, 'bottom');
    if strcmp(ym, 'manual'), ylim(ax, yl); end
end

function [x, o, xl, dr, xlab] = centredX(P, zero)
% x-axis of the night-profile figures. zero = 'lightsOn' (default): 0 = lights-on,
% the night (shaded) on the left, the day after it on the right - the order in which
% they were recorded, so each night's line stays one piece. zero = 'lightsOff':
% 0 = lights-off, the light phase moved before it (shown left; it is the day after).
    x = P.mid(:)'; o = 1:numel(x); dH = P.darkHours;
    if nargin < 2 || strcmpi(zero, 'lightsOn')
        x = x - dH; xl = [-dH, 24 - dH]; dr = [-dH 0]; xlab = 'Hours from lights-on';
    else
        L = ~P.dark(:)'; x(L) = x(L) - 24; [x, o] = sort(x);
        xl = [-(24 - dH), dH]; dr = [0 dH]; xlab = 'Hours from lights-off';
    end
end

function [xx, yy] = gapAt0(x, y, zero)
% lightsOff layout only: break a single night's line between the light phase (x < 0,
% the day after that night) and the night
    xx = x; yy = y;
    if nargin > 2 && strcmpi(zero, 'lightsOn'), return; end
    k = find(x < 0, 1, 'last');
    if isempty(k) || k == numel(x), return; end
    xx = [x(1:k), NaN, x(k + 1:end)]; yy = [y(1:k), NaN, y(k + 1:end)];
end

function fitY(ax)
% y-axis from 0 to just above the highest data point (all lines, markers and error bars)
    ylim(ax, 'auto'); yl = ylim(ax);
    ylim(ax, [0 yl(2)]);
end

function shadeRuns(ax, x, on, w, col, yl)
% shade contiguous runs of bins (centres x, width w) where on is true, behind the data
    on = on(:)'; x = x(:)';
    d = diff([0 on 0]); s = find(d == 1); e = find(d == -1) - 1;
    for k = 1:numel(s)
        shadeBox(ax, x(s(k)) - w / 2, x(e(k)) + w / 2, yl(1), yl(2), col);
    end
end

function m = nanmed(v)
    m = median(v(isfinite(v)));
end

function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end

function [x, y, se, ub] = hourlyFreeRestPooled(As, opt)
% identity-free rest per clock hour for one session made of several parts (cell of
% sleapIndividuals structs): counts pooled by hour (hours with less than ~1 animal-min of
% samples left out), and NaN in hours without data so that lines break only where nothing was tracked
    H = []; ND = []; NR = []; B5 = [];
    for k = 1:numel(As)
        A = As{k}; b = A.blocks(1);
        [nd, nr, tt] = freeRestCount(b.t, b.X, b.Y, 1, A.restSpeedPx);
        % clock hours from midnight of the session's first day (parts of one session share its start day)
        habs = floor(startHour(A) + tt / 3600 + 24 * (floor(toDatenum(A.options.StartTime)) - floor(toDatenum(As{1}.options.StartTime))));
        b5 = floor((startHour(A) + tt / 3600 + 24 * (floor(toDatenum(A.options.StartTime)) - floor(toDatenum(As{1}.options.StartTime)))) * 12);
        ok = isfinite(habs(:)) & isfinite(nd(:)) & isfinite(nr(:));
        habs = habs(:); b5 = b5(:); nd = nd(:); nr = nr(:);
        H = [H; habs(ok)]; ND = [ND; nd(ok)]; NR = [NR; nr(ok)]; B5 = [B5; b5(ok)]; %#ok<AGROW>
    end
    ub = (min(H):max(H))';
    sd = accumarray(H - min(H) + 1, ND, [numel(ub) 1]); sr = accumarray(H - min(H) + 1, NR, [numel(ub) 1]);
    y = 100 * sr ./ sd;
    y(sd <= 600) = NaN;                       % same rule as before: at least ~1 animal-min of samples in the hour
    % s.e.m. across the 5-min bins of each hour (variation of rest within the hour)
    se = nan(numel(ub), 1);
    s5d = accumarray(B5 - min(B5) + 1, ND); s5r = accumarray(B5 - min(B5) + 1, NR);
    p5 = 100 * s5r ./ s5d; h5 = floor((min(B5):max(B5))' / 12);
    for i = 1:numel(ub)
        v = p5(h5 == ub(i) & s5d > 0);
        if numel(v) >= 3 && isfinite(y(i)), se(i) = std(v) / sqrt(numel(v)); end
    end
    x = sinceLightsOff(mod(ub + 0.5, 24), opt);
    % keep the order of time (hours from the start day); sinceLightsOff wraps, so unwrap
    x = x(1) + (ub - ub(1));
end

function [x, y] = hourlyFreeRest(A, opt)
% identity-free rest per clock hour (same test as dlcGroupRest and the
% 'Identity-free group rest' line of sleapIndividuals), x = hours since lights-off
    b = A.blocks(1);
    [nd, nr, tt] = freeRestCount(b.t, b.X, b.Y, 1, A.restSpeedPx);
    habs = startHour(A) + tt / 3600;                               % hours from the start day's midnight
    hb = floor(habs); ub = unique(hb);
    y = nan(numel(ub), 1);
    for i = 1:numel(ub)
        w = hb == ub(i);
        if sum(nd(w)) > 600, y(i) = 100 * sum(nr(w)) / sum(nd(w)); end   % at least ~1 animal-min of samples
    end
    x = sinceLightsOff(mod(ub + 0.5, 24), opt);
    [x, o] = sort(x); y = y(o);
end

function [nd, nr, tt] = freeRestCount(t, X, Y, lag, speed)
% copy of sleapIndividuals' groupRestCount: an animal rests at t if some
% detection lies within speed*lag of it at t-lag and at t+lag; labels unused
    maxD = speed * lag; nF = numel(t);
    nd = zeros(nF, 1); nr = zeros(nF, 1); okF = false(nF, 1);
    tol = 0.3 * lag; t = t(:);
    I1 = interp1(t, (1:nF)', t - lag, 'nearest'); I2 = interp1(t, (1:nF)', t + lag, 'nearest');
    for f = 1:nF
        i1 = I1(f); i2 = I2(f);
        if isnan(i1) || isnan(i2) || abs(t(i1) - (t(f) - lag)) > tol || abs(t(i2) - (t(f) + lag)) > tol, continue; end
        a = isfinite(X(f, :)); b = isfinite(X(i1, :)); c = isfinite(X(i2, :));
        if ~any(a) || sum(b) < sum(a) || sum(c) < sum(a), continue; end
        x = X(f, a)'; y = Y(f, a)';
        db = min(hypot(x - X(i1, b), y - Y(i1, b)), [], 2);
        dc = min(hypot(x - X(i2, c), y - Y(i2, c)), [], 2);
        nd(f) = numel(x); nr(f) = sum(db <= maxD & dc <= maxD); okF(f) = true;
    end
    nd = nd(okF); nr = nr(okF); tt = t(okF);
end
