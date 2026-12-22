%% checkBundle.m - run in a FRESH MATLAB session from the code folder, before depositing.
% Lists every file and toolbox the code needs. Files outside this folder mean
% something is missing from the bundle (copy it in, or remove the call).
restoredefaultpath; addpath(pwd);
f = dir('*.m'); f = f(~strcmp({f.name}, 'checkBundle.m'));
names = fullfile(pwd, {f.name});
[fList, pList] = matlab.codetools.requiredFilesAndProducts(names);
outside = fList(~startsWith(fList, pwd));
if isempty(outside)
    fprintf('All %d required files are in this folder.\n', numel(fList));
else
    fprintf('Required files OUTSIDE this folder (add them to the bundle):\n'); fprintf('  %s\n', outside{:});
end
fprintf('Products needed:\n'); fprintf('  %s %s\n', [{pList.Name}; {pList.Version}]);
