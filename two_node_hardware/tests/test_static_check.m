d = fileparts(fileparts(mfilename('fullpath')));
cd(d);
cfg = ddca2_config("A"); ddca2_addPaths(cfg);
files = [dir(fullfile(d, '*.m')); dir(fullfile(d, 'tests', '*.m'))];
for k = 1:numel(files)
    issues = codeIssues(fullfile(files(k).folder, files(k).name));
    t = issues.Issues;
    fprintf('== %s : %d issues\n', files(k).name, height(t));
    for j = 1:height(t)
        fprintf('   [%s] line %d: %s\n', string(t.Severity(j)), t.LoopStartLine(j), t.Description(j));
    end
end
fprintf('\n== Dependencies\n');
[fl, pl] = matlab.codetools.requiredFilesAndProducts(fullfile({files.folder}, {files.name}));
fprintf('%s\n', string(fl).');
fprintf('Products: %s\n', strjoin(string({pl.Name}), ', '));
