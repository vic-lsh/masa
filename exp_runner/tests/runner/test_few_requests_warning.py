import logging

from exp_runner.runner.experiment_driver import ExpDriver


def _warn(tmp_path, caplog):
    with caplog.at_level(logging.WARNING, logger="exp_runner.runner.experiment_driver"):
        ExpDriver._warn_on_few_requests(
            ExpDriver, "sched_fifo,ac_rajomon", tmp_path
        )
    return [r.getMessage() for r in caplog.records]


def test_warns_when_a_result_file_is_nearly_empty(tmp_path, caplog):
    (tmp_path / "r300_api.csv").write_text("api,latency\nx,1\n")
    messages = _warn(tmp_path, caplog)
    assert len(messages) == 1
    assert "r300_api.csv" in messages[0] and "only 1 requests" in messages[0]


def test_silent_when_enough_requests_are_logged(tmp_path, caplog):
    (tmp_path / "r300_api.csv").write_text("api,latency\n" + "x,1\n" * 50)
    (tmp_path / "cpu_stats.csv").write_text("t,cpu\n")
    assert _warn(tmp_path, caplog) == []
