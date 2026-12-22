function M = jarMeasure(sheet, varargin)
%JARMEASURE  Measure the OUTER edge of the jar in every session, for the
%scale (jarScale). Does not change the analysis circle (roi.mat).
%
%   M = jarMeasure('G:\...\sessions.xlsx')
%
%   For each session a frame of its first video is shown. Click 4-8 points
%   around the OUTER edge of the jar, spread around the circle, then press
%   Enter. A circle is fitted and drawn; confirm or click again. Saved as
%   jar_outer.mat (circle [x y r], points) in the session's results folder.
%   Sessions already measured are skipped (option 'Redo', true).
%   Keys while clicking:  N = next frame (other times / other videos of the
%   session, the least over- or under-exposed first), P = previous frame,
%   C = contrast on/off, Backspace = remove last point, Enter = done.
%   Options: 'Redo' (false), 'Only' {session names} (only these, implies
%   Redo for them), 'Frame' (fraction into the first video, 0.1)
%
%   jarMeasure(xls51, 'Only', {'5-1_20190711_1'})     % redo one session
    p = inputParser;
    p.addParameter('Redo', false);
    p.addParameter('Only', {});
    p.addParameter('Frame', 0.1);
    p.parse(varargin{:}); opt = p.Results;
    if ischar(opt.Only), opt.Only = {opt.Only}; end
    T = readtable(sheet, 'TextType', 'char');
    n = height(T); M = table(T.name, nan(n, 1), nan(n, 1), nan(n, 1), 'VariableNames', {'session', 'x', 'y', 'r'});
    for k = 1:n
        if ~isempty(opt.Only) && ~any(strcmp(opt.Only, T.name{k})), continue; end
        redo = opt.Redo || ~isempty(opt.Only);
        out = fullfile(T.outFolder{k}, 'jar_outer.mat');
        if exist(out, 'file') && ~redo
            tmp = load(out); M{k, 2:4} = tmp.circle;
            fprintf('  %-28s already measured: r = %.1f px\n', T.name{k}, tmp.circle(3)); continue
        end
        V = aviDir(T.videos{k});
        if isempty(V), fprintf('  %-28s no videos found\n', T.name{k}); continue; end
        cand = candidates(V, opt.Frame);              % frames to choose from, best exposed first
        j = 1; enh = false;
        while true
            [x, y, j, enh] = clickEdge(cand, j, enh, T.name{k});
            h = gcf;
            if numel(x) < 3
                close(h); fprintf('  %-28s skipped (fewer than 3 points)\n', T.name{k}); break
            end
            c = fitCircle(x, y);
            th = linspace(0, 2 * pi, 200);
            plot(c(1) + c(3) * cos(th), c(2) + c(3) * sin(th), 'g-', 'LineWidth', 1.5);
            plot(x, y, 'r+', 'MarkerSize', 10, 'LineWidth', 1.5);
            res = abs(hypot(x - c(1), y - c(2)) - c(3));
            title(sprintf('r = %.1f px, points off the circle by up to %.1f px', c(3), max(res)));
            a = questdlg('Does the green circle follow the outer edge?', T.name{k}, 'Yes', 'Click again', 'Yes');
            close(h);
            if strcmp(a, 'Yes')
                circle = c; points = [x y]; %#ok<NASGU>
                if ~exist(T.outFolder{k}, 'dir'), mkdir(T.outFolder{k}); end
                save(out, 'circle', 'points');
                M{k, 2:4} = c;
                fprintf('  %-28s r = %.1f px (points within %.1f px)\n', T.name{k}, c(3), max(res));
                break
            end
        end
    end
end


function cand = candidates(V, frac0)
% frames from every video of the session at several times; ordered so the
% first is the requested one if it is well exposed, then by exposure
    cand = struct('file', {}, 'frame', {}, 'img', {}, 'bad', {}, 'label', {});
    fr = unique([frac0, 0.5, 0.9, 0.3, 0.7]);
    for v = 1:numel(V)
        f = fullfile(V(v).folder, V(v).name);
        try, nf = videoFrames(f); catch, continue; end
        for q = fr
            i = max(1, round(q * nf));
            try, img = readFrameSafe(f, i); catch, continue; end
            g = img; if size(g, 3) > 1, g = rgb2gray(g); end
            g = double(g); if max(g(:)) > 1, g = g / 255; end
            bad = mean(g(:) > 0.97) + mean(g(:) < 0.03);   % share saturated or black
            cand(end + 1) = struct('file', f, 'frame', i, 'img', img, 'bad', bad, ...
                                   'label', sprintf('%s frame %d', V(v).name, i)); %#ok<AGROW>
        end
        if numel(cand) >= 40, break; end                % enough to choose from
    end
    if isempty(cand), error('jarMeasure:frames', 'No frame could be read.'); end
    first = cand(1); rest = cand(2:end);
    [~, o] = sort([rest.bad]); rest = rest(o);
    if first.bad > 0.05, cand = [rest, first]; [~, o] = sort([cand.bad]); cand = cand(o);
    else, cand = [first, rest]; end
end


function [x, y, j, enh] = clickEdge(cand, j, enh, name)
% click points one at a time; N/P change frame, C contrast, Backspace undo
    x = []; y = [];
    h = figure('Name', name, 'Color', 'w');
    while true
        clf(h); img = cand(j).img;
        if enh
            g = img; if size(g, 3) > 1, g = rgb2gray(g); end
            img = adapthisteq(im2double(g), 'ClipLimit', 0.02);
        end
        imshow(img); hold on
        if ~isempty(x), plot(x, y, 'r+', 'MarkerSize', 12, 'LineWidth', 1.5); end
        title({sprintf('%s: click 4-8 points on the OUTER jar edge, then Enter', name), ...
               sprintf('frame %d of %d (%s, %.0f%% over/under-exposed)  N/P = other frame, C = contrast, Backspace = undo', ...
                       j, numel(cand), cand(j).label, 100 * cand(j).bad)}, 'Interpreter', 'none', 'FontSize', 9);
        [xi, yi, b] = ginput(1);
        if isempty(b), return; end                       % Enter
        switch b
            case {110, 78}, j = mod(j, numel(cand)) + 1;            % N
            case {112, 80}, j = mod(j - 2, numel(cand)) + 1;        % P
            case {99, 67},  enh = ~enh;                             % C
            case 8, if ~isempty(x), x(end) = []; y(end) = []; end   % Backspace
            case {1, 2, 3}
                sz = size(cand(j).img);
                if xi >= 1 && yi >= 1 && xi <= sz(2) && yi <= sz(1), x(end + 1, 1) = xi; y(end + 1, 1) = yi; end
        end
    end
end


function c = fitCircle(x, y)
% least-squares circle (Kasa)
    x = x(:); y = y(:);
    A = [x, y, ones(size(x))]; b = -(x .^ 2 + y .^ 2);
    s = A \ b;
    xc = -s(1) / 2; yc = -s(2) / 2;
    c = [xc, yc, sqrt(xc ^ 2 + yc ^ 2 - s(3))];
end
