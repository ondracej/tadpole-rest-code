function G = groupSizes(h5Folder, varargin)
%GROUPSIZES  Size of the animals of a group without identities: in every
%frame in which all animals are found, the animals are sorted by size; the
%median over frames per rank gives the size of the smallest, 2nd smallest,
%... animal. Works with SLEAP and converted DeepLabCut .h5 files.
%
%   G = groupSizes('G:\Tadpoles\DLC_h5_unfiltered', 'Files', '^2019', 'PxPerMm', 4.96)
%   G = groupSizes('G:\Tadpoles\6Tadpoles_Grp1\H5forAnalysis_11-09', 'PxPerMm', 4.97)
%
%   Options
%     'Nodes'    the two points measured (default {'left eye', 'right eye'};
%                e.g. {'tectum', 'gut'})
%     'PxPerMm'  scale (default 1 = px)
%     'Files'    regexp the file names must match (default all .h5)
%     'MaxFrames' frames used per file, spread evenly (default 2000)
%   Output G: rank, median size, 25-75% range; plus the spread of the group
%   (largest / smallest).
    p = inputParser;
    p.addParameter('Nodes', {'left eye', 'right eye'});
    p.addParameter('PxPerMm', 1);
    p.addParameter('Files', '');
    p.addParameter('MaxFrames', 2000);
    p.parse(varargin{:}); opt = p.Results;
    F = dir(fullfile(h5Folder, '**', '*.h5'));
    if ~isempty(opt.Files), F = F(~cellfun(@isempty, regexp({F.name}, opt.Files, 'once'))); end
    if isempty(F), error('groupSizes:none', 'No .h5 files.'); end
    R = []; nAll = [];
    for k = 1:numel(F)
        f = fullfile(F(k).folder, F(k).name);
        tr = h5read(f, '/tracks');                       % frames x nodes x 2 x animals
        if ndims(tr) < 4, tr = reshape(tr, size(tr, 1), size(tr, 2), size(tr, 3), 1); end
        nodes = lower(regexprep(cellstr(string(h5read(f, '/node_names'))), '[\s\x00]+$', ''));
        a = find(strcmp(nodes, lower(opt.Nodes{1})), 1); b = find(strcmp(nodes, lower(opt.Nodes{2})), 1);
        if isempty(a) || isempty(b)
            error('groupSizes:nodes', '%s has nodes %s, not "%s" and "%s".', F(k).name, strjoin(nodes, ', '), opt.Nodes{:});
        end
        d = squeeze(hypot(tr(:, a, 1, :) - tr(:, b, 1, :), tr(:, a, 2, :) - tr(:, b, 2, :)));   % frames x animals
        if isvector(d), d = d(:); end
        nA = size(d, 2); nAll(end + 1) = nA; %#ok<AGROW>
        full = find(all(isfinite(d), 2));
        if isempty(full), continue; end
        full = full(unique(round(linspace(1, numel(full), min(opt.MaxFrames, numel(full))))));
        R = [R; sort(d(full, :), 2)]; %#ok<AGROW>
    end
    if isempty(R), error('groupSizes:none', 'No frame with all animals found.'); end
    R = R / opt.PxPerMm;
    un = ternary(opt.PxPerMm == 1, 'px', 'mm');
    nA = size(R, 2);
    md = median(R, 1)'; q1 = prctile(R, 25, 1)'; q3 = prctile(R, 75, 1)';
    G = table((1:nA)', md, q1, q3, 'VariableNames', {'rank', 'median', 'q25', 'q75'});
    fprintf('%s: %s - %s distance (%s), %d frames with all %d animals\n', h5Folder, opt.Nodes{1}, opt.Nodes{2}, un, size(R, 1), nA);
    for r = 1:nA
        fprintf('  animal %d (smallest = 1): %6.2f  (middle half %.2f - %.2f)\n', r, md(r), q1(r), q3(r));
    end
    fprintf('  largest / smallest: %.2f; largest / median of the others: %.2f\n', md(end) / md(1), md(end) / median(md(1:end - 1)));
end


function o = ternary(c, a, b)
    if c, o = a; else, o = b; end
end
