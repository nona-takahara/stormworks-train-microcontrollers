#!/usr/bin/env node
// Stormworksとの入出力に関する唯一のコマンド入口。
// 個々のマイコン名やローカルパスはここへ埋め込まず、Git管理外の設定から読む。
import path from "node:path";
import { fileURLToPath } from "node:url";
import { loadConfiguration } from "./config.mjs";
import { discoverProjects, selectProjects } from "./discovery.mjs";
import { StormMclAdapter } from "./storm-mcl.mjs";
import { buildProject, checkProject, exportProject, importProject } from "./operations.mjs";
import fs from "node:fs";
import { runVehicleBatch, runVehicleCommand } from "./vehicle.mjs";
import { formatWiring, microcontrollerEdges, readWiring, vehicleSourcePath } from "./wiring.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(here, "../..");

function usage() {
    return `Usage:
  pnpm microcontroller build <project-path...> | --all
  pnpm microcontroller check <project-path...> | --all
  pnpm microcontroller export <project-path...> | --all
  pnpm microcontroller import <project-path...> | --all
  pnpm microcontroller vehicle-scan <vehicle...> | --all     vehicles/ のビークルから、対応表に足りないマイコンの位置と個体ごとの値を書き足す(既存は上書きしない)
  pnpm microcontroller vehicle-swap <vehicle...> | --all     vehicles/ のビークルを対応表に従って差し替え、vehicle-out/ へ書き出す(vehicles/ もゲーム側も変えない)
  pnpm microcontroller vehicle-install <vehicle...> | --all  vehicle-out/ をバックアップを取ってゲーム側へ置く
  pnpm microcontroller vehicle-wiring <vehicle> [--edges]  vehicles/ のビークルの結線を、マイコンのポートごとに表示する(読むだけ)。--edges はマイコン間の結線だけを「送り側 ==> 受け側」で出す

<project-path> はプロジェクトディレクトリのリポジトリルートからの相対パス
(例: CHUSO/CHUSO1800_Traction_Controller_LuaCore)。--allは発見された全build.jsonを対象にする。
<vehicle> は vehicles/ からの相対パス(例: CHUSO2000/CHUSO2000_2001)。拡張子は省ける。
vehicle-scan / swap / install の --all は vehicles/ の全ビークルが対象。swap は対応表に project が無いもの、
install は vehicle-out/ に無いものを飛ばす。複数を処理するときは、失敗があっても残りを続け、最後に失敗を返す。`;
}

const VEHICLE_COMMANDS = ["vehicle-scan", "vehicle-swap", "vehicle-install", "vehicle-wiring"];

function parseArguments(argv) {
    const [command, ...rest] = argv;
    if (command === "vehicle-wiring") {
        const edges = rest.includes("--edges");
        const names = rest.filter((a) => a !== "--edges");
        if (names.length !== 1 || names[0].startsWith("-")) throw new Error("vehicle-wiring takes exactly one vehicle file name (and optionally --edges)");
        return { command, vehicle: names[0], edges };
    }
    if (VEHICLE_COMMANDS.includes(command)) {
        const all = rest.includes("--all");
        const names = rest.filter((a) => a !== "--all");
        const option = names.find((a) => a.startsWith("-"));
        if (option) throw new Error(`Unknown option: ${option}`);
        if (all && names.length > 0) throw new Error("Do not combine vehicle names with --all");
        if (!all && names.length === 0) throw new Error(`${command} takes vehicle file names, or --all`);
        return { command, vehicles: names, all };
    }
    if (!["build", "check", "export", "import"].includes(command)) {
        throw new Error(`${usage()}${command ? `\n\nUnknown command: ${command}` : ""}`);
    }
    let all = false;
    const ids = [];
    // 引数なしで全件を処理すると、設定追加後に操作範囲が暗黙に広がる。
    // そのため全件操作だけは、常に利用者が--allを明記する契約にしている。
    for (const argument of rest) {
        if (argument === "--all") all = true;
        else if (argument.startsWith("-")) throw new Error(`Unknown option: ${argument}`);
        else ids.push(argument);
    }
    return { command, ids, all };
}

export async function main(argv = process.argv.slice(2), dependencies = {}) {
    const parsed = parseArguments(argv);
    if (parsed.command === "vehicle-wiring") {
        // 読むだけ。ゲーム側にも vehicles/ にも書かず、ゲーム側の設定(.env)も要らない。
        const wiring = readWiring(fs.readFileSync(vehicleSourcePath(repoRoot, parsed.vehicle)));
        return console.log(parsed.edges ? microcontrollerEdges(wiring).join("\n") : formatWiring(wiring));
    }
    const config = (dependencies.loadConfiguration ?? loadConfiguration)(repoRoot);
    if (parsed.vehicles !== undefined) {
        // vehicle-swapだけがstorm-mclを使う。scanとinstallは依存CLIが無くても動かす。
        const adapter = parsed.command === "vehicle-swap"
            ? dependencies.adapter ?? new StormMclAdapter(repoRoot)
            : dependencies.adapter;
        if (!parsed.all && parsed.vehicles.length === 1) {
            return runVehicleCommand(parsed.command, parsed.vehicles[0], config, adapter, dependencies);
        }
        return runVehicleBatch(parsed.command, parsed.vehicles, parsed.all, config, adapter, dependencies);
    }
    const discover = dependencies.discoverProjects ?? discoverProjects;
    const projects = selectProjects(discover(repoRoot), parsed.ids, parsed.all);
    // Lua単体のbuildはstorm-mclを使わない。依存CLIが未導入でもLua生成だけは
    // 実行できるよう、この場合はアダプターの生成自体を避ける。
    const adapter = parsed.command === "build"
        ? dependencies.adapter
        : dependencies.adapter ?? new StormMclAdapter(repoRoot);

    // 複数対象は指定順(--allなら発見順をid順に揃えたもの)に直列実行する。途中で
    // 失敗したとき、どの対象まで完了したかをログの順序から判断できることを
    // 並列実行より優先している。
    for (const project of projects) {
        console.log(`[${project.id}] ${parsed.command}`);
        if (parsed.command === "build") await buildProject(config, project, dependencies);
        if (parsed.command === "check") checkProject(config, project, adapter);
        if (parsed.command === "export") {
            const result = await exportProject(config, project, adapter, dependencies);
            console.log(result.changed ? `Wrote ${result.destination}` : `No write: ${result.destination}`);
        }
        if (parsed.command === "import") await importProject(config, project, adapter, dependencies);
    }
}

// 他のNodeスクリプトからmainを呼べるようにしつつ、直接実行時だけCLIとして終了値を設定する。
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
    main().catch((error) => {
        console.error(`[error] ${error.message}`);
        process.exitCode = 1;
    });
}
