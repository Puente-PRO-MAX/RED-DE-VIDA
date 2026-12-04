import unittest
from unittest.mock import MagicMock, patch

from app_flask import app as flask_app


class FlaskApiTests(unittest.TestCase):
    def setUp(self):
        flask_app.app.config.update(TESTING=True, SECRET_KEY="test-only-secret")
        self.client = flask_app.app.test_client()

    def log_in_test_user(self):
        with self.client.session_transaction() as browser_session:
            browser_session["usuario_id"] = 7

    @patch("app_flask.app.database_cursor")
    def test_api_state_is_private_to_logged_in_user(self, database_cursor):
        self.log_in_test_user()
        cursor = MagicMock()
        cursor.fetchone.return_value = None
        cursor.fetchall.return_value = []
        database_cursor.return_value.__enter__.return_value = (MagicMock(), cursor)

        response = self.client.get("/api/state")

        self.assertEqual(response.status_code, 200)
        statements = [call.args[0] for call in cursor.execute.call_args_list]
        self.assertIn("WHERE user_id = %s", statements[0])
        self.assertIn("WHERE user_id = %s", statements[1])
        self.assertIn("WHERE user_id = %s", statements[2])
        self.assertEqual(
            [call.args[1] for call in cursor.execute.call_args_list],
            [(7,), (7,), (7,)],
        )

    @patch("app_flask.app.database_cursor")
    def test_api_state_requires_login(self, database_cursor):
        response = self.client.get("/api/state")

        self.assertEqual(response.status_code, 401)
        database_cursor.assert_not_called()

    @patch("app_flask.app.database_cursor")
    def test_checkin_requires_login(self, database_cursor):
        response = self.client.post(
            "/api/checkin",
            json={"day": "2026-12-04", "mood": "bien"},
        )

        self.assertEqual(response.status_code, 401)
        database_cursor.assert_not_called()

    @patch("app_flask.app.database_cursor")
    def test_checkin_uses_parameterized_upsert(self, database_cursor):
        self.log_in_test_user()
        connection = MagicMock()
        cursor = MagicMock()
        database_cursor.return_value.__enter__.return_value = (connection, cursor)

        response = self.client.post(
            "/api/checkin",
            json={"day": "2026-12-04", "mood": "bien"},
        )

        self.assertEqual(response.status_code, 200)
        statement, parameters = cursor.execute.call_args.args
        self.assertIn("%s", statement)
        self.assertNotIn("2026-12-04", statement)
        self.assertIn("user_id", statement)
        self.assertEqual(parameters, (7, "2026-12-04", "bien"))
        connection.commit.assert_called_once()

    @patch("app_flask.app.database_cursor")
    def test_invalid_checkin_is_rejected_before_database_access(self, database_cursor):
        self.log_in_test_user()
        response = self.client.post(
            "/api/checkin",
            json={"day": "2026-02-30", "mood": "bien"},
        )

        self.assertEqual(response.status_code, 400)
        database_cursor.assert_not_called()

    @patch("app_flask.app.database_cursor")
    def test_non_string_mood_is_rejected_before_database_access(self, database_cursor):
        self.log_in_test_user()
        response = self.client.post(
            "/api/checkin",
            json={"day": "2026-12-04", "mood": ["bien"]},
        )

        self.assertEqual(response.status_code, 400)
        database_cursor.assert_not_called()

    def test_flask_serves_the_site_and_registration_form(self):
        site_response = self.client.get("/index.html")
        self.assertEqual(site_response.status_code, 302)
        site_response.close()

        self.log_in_test_user()
        site_response = self.client.get("/index.html")
        self.assertEqual(site_response.status_code, 200)
        site_response.close()

        register_response = self.client.get("/register")
        self.assertEqual(register_response.status_code, 200)
        register_response.close()

    @patch.dict("os.environ", {"RED_VIDA_ALLOWED_EMAIL": "owner@example.com"})
    @patch("app_flask.app.database_cursor")
    def test_registration_is_limited_to_configured_email(self, database_cursor):
        response = self.client.post(
            "/register",
            data={
                "nombre": "Otra persona",
                "correo": "other@example.com",
                "password": "test-password",
            },
        )

        self.assertEqual(response.status_code, 200)
        self.assertIn("limitado a la cuenta autorizada", response.get_data(as_text=True))
        database_cursor.assert_not_called()

    def test_internal_files_are_not_served_as_site_assets(self):
        self.assertEqual(self.client.get("/database/mysql-schema.sql").status_code, 404)
        self.assertEqual(self.client.get("/.git/config").status_code, 404)

    @patch.dict("os.environ", {"PORT": "5500", "RED_VIDA_ALLOWED_EMAIL": ""})
    @patch("app_flask.app.init_db")
    def test_public_start_requires_an_authorized_account(self, init_db):
        with self.assertRaisesRegex(RuntimeError, "RED_VIDA_ALLOWED_EMAIL"):
            flask_app.create_app()
        init_db.assert_not_called()


if __name__ == "__main__":
    unittest.main()
